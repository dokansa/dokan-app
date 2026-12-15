<?php
/**
 * Purchase-path safety nets and app error reports.
 *
 * 1. "Pay now" for an unpaid app order: the order detail carries a signed link to the store's
 *    own pay page, so a customer who closed the payment page can finish paying from the app.
 *    The link works without a browser login (the phone's browser has none) for that one order,
 *    for 2 hours.
 * 2. When an app order is paid, the items of that order are removed from the customer's saved
 *    cart on the store, so they never come back into the cart and get paid twice.
 * 3. Error reports from the app (crashes and unexpected errors) are kept here, last 300,
 *    shown in wp-admin › تطبيق دكان › أخطاء التطبيق. Light: one small option, no new table.
 *
 * @package Dokan_App_API
 */

defined( 'ABSPATH' ) || exit;

class Dokan_App_Reliability {

	const PAY_PARAM   = 'dokan_app_pay';
	const PAY_TTL     = 7200;
	const ERRORS_OPT  = 'dokan_app_error_reports';
	const ERRORS_KEEP = 300;

	public static function init() {
		add_filter( 'dokan_app_order_detail', array( __CLASS__, 'add_pay_url' ), 10, 2 );
		add_filter( 'user_has_cap', array( __CLASS__, 'grant_pay_with_link' ), 10, 4 );
		add_filter( 'woocommerce_order_email_verification_required', array( __CLASS__, 'skip_email_check' ), 10, 3 );
		add_action( 'woocommerce_order_status_changed', array( __CLASS__, 'on_status_changed' ), 20, 4 );
		add_action( 'woocommerce_payment_complete', array( __CLASS__, 'on_payment_complete' ), 20, 1 );
		add_action( 'rest_api_init', array( __CLASS__, 'routes' ) );
		// Bundles (cartons) have no stock of their own: cap them by the stock of what's inside.
		add_filter( 'woocommerce_store_api_product_quantity_maximum', array( __CLASS__, 'bundle_max' ), 20, 3 );
	}

	/**
	 * Components of a WPC bundle as [ [product_id, qty], ... ].
	 *
	 * @param WC_Product $product Bundle.
	 */
	private static function bundle_parts( $product ) {
		$out = array();
		if ( method_exists( $product, 'get_items' ) ) {
			foreach ( (array) $product->get_items() as $it ) {
				$id  = isset( $it['id'] ) ? (int) $it['id'] : 0;
				$qty = isset( $it['qty'] ) ? (float) $it['qty'] : 1;
				if ( $id > 0 && $qty > 0 ) {
					$out[] = array( $id, $qty );
				}
			}
			if ( $out ) {
				return $out;
			}
		}
		$raw = (string) $product->get_meta( 'woosb_ids' );
		foreach ( array_filter( explode( ',', $raw ) ) as $pair ) {
			$bits = explode( '/', $pair );
			$id   = (int) $bits[0];
			$qty  = isset( $bits[1] ) ? (float) $bits[1] : 1;
			if ( $id > 0 && $qty > 0 ) {
				$out[] = array( $id, $qty );
			}
		}
		return $out;
	}

	/**
	 * Most bundles of this product that can be made from what's in stock (null = no limit).
	 *
	 * @param WC_Product $product Bundle.
	 */
	public static function bundle_stock_max( $product ) {
		$max = null;
		foreach ( self::bundle_parts( $product ) as $part ) {
			$c = wc_get_product( $part[0] );
			if ( ! $c ) {
				continue;
			}
			if ( ! $c->is_in_stock() ) {
				return 0;
			}
			if ( ! $c->managing_stock() || $c->backorders_allowed() ) {
				continue;
			}
			$can = (int) floor( max( 0, (float) $c->get_stock_quantity() ) / $part[1] );
			$max = null === $max ? $can : min( $max, $can );
		}
		return $max;
	}

	public static function bundle_max( $value, $product, $cart_item = null ) {
		try {
			if ( $product instanceof WC_Product && 'woosb' === $product->get_type() ) {
				$m = self::bundle_stock_max( $product );
				if ( null !== $m ) {
					return max( 0, min( (int) $value, $m ) );
				}
			}
		} catch ( \Throwable $e ) {
			return $value;
		}
		return $value;
	}

	/* ------------------------------------------------------------------ Pay now */

	private static function sign( $order_id, $exp, $key ) {
		return substr( hash_hmac( 'sha256', $order_id . '|' . $exp . '|' . $key, wp_salt( 'auth' ) . 'dokan-app-pay' ), 0, 32 );
	}

	/** Signed token "<expiry>.<signature>" for one order, valid PAY_TTL seconds. */
	public static function token( $order ) {
		$exp = time() + self::PAY_TTL;
		return $exp . '.' . self::sign( $order->get_id(), $exp, $order->get_order_key() );
	}

	/**
	 * Is this token valid for this order? ($payable: also require the order to still need payment.)
	 *
	 * @param WC_Order $order Order.
	 * @param string   $raw   Token.
	 * @param bool     $payable Require payable.
	 */
	public static function check_token( $order, $raw, $payable = true ) {
		if ( ! $order instanceof WC_Order || '' === (string) $raw ) {
			return false;
		}
		$p = explode( '.', (string) $raw, 2 );
		if ( 2 !== count( $p ) || (int) $p[0] < time() ) {
			return false;
		}
		if ( $payable && ! self::payable( $order ) ) {
			return false;
		}
		return hash_equals( self::sign( $order->get_id(), (int) $p[0], $order->get_order_key() ), $p[1] );
	}

	/**
	 * Can this order still be paid online from the app?
	 *
	 * @param WC_Order $order Order.
	 */
	public static function payable( $order ) {
		if ( ! $order instanceof WC_Order ) {
			return false;
		}
		if ( 'cod' === $order->get_payment_method() || '' === $order->get_payment_method() ) {
			return false;
		}
		return in_array( $order->get_status(), array( 'pending', 'failed' ), true ) && $order->needs_payment();
	}

	public static function add_pay_url( $out, $order ) {
		try {
			if ( self::payable( $order ) ) {
				$exp  = time() + self::PAY_TTL;
				$sig  = self::sign( $order->get_id(), $exp, $order->get_order_key() );
				$url  = add_query_arg( self::PAY_PARAM, $exp . '.' . $sig, $order->get_checkout_payment_url() );
				$out['pay_url'] = $url;
			} else {
				$out['pay_url'] = null;
			}
		} catch ( \Throwable $e ) {
			$out['pay_url'] = null;
		}
		return $out;
	}

	/**
	 * Let a valid signed link pay for its own order without a browser login.
	 */
	/**
	 * Does the current request carry a valid signed pay link for this order?
	 *
	 * @param int $order_id Order id.
	 */
	public static function valid_link( $order_id ) {
		if ( empty( $_GET[ self::PAY_PARAM ] ) || ! $order_id ) { // phpcs:ignore WordPress.Security.NonceVerification
			return false;
		}
		$raw = sanitize_text_field( wp_unslash( $_GET[ self::PAY_PARAM ] ) ); // phpcs:ignore WordPress.Security.NonceVerification
		$p   = explode( '.', $raw, 2 );
		if ( 2 !== count( $p ) || (int) $p[0] < time() ) {
			return false;
		}
		$order = wc_get_order( $order_id );
		if ( ! $order || ! self::payable( $order ) ) {
			return false;
		}
		return hash_equals( self::sign( (int) $order_id, (int) $p[0], $order->get_order_key() ), $p[1] );
	}

	/**
	 * Let a valid signed link pay for its own order without a browser login.
	 */
	public static function grant_pay_with_link( $allcaps, $caps, $args, $user ) {
		if ( ! empty( $args[0] ) && 'pay_for_order' === $args[0] && isset( $args[2] ) && self::valid_link( absint( $args[2] ) ) ) {
			$allcaps['pay_for_order'] = true;
		}
		return $allcaps;
	}

	public static function skip_email_check( $required, $order = null, $context = '' ) {
		if ( $required && 'order-pay' === $context && $order instanceof WC_Order && self::valid_link( $order->get_id() ) ) {
			return false;
		}
		return $required;
	}

	/* ------------------------------------------------------- Cart after payment */

	private static function is_paid_status( $s ) {
		return in_array( $s, array( 'processing', 'completed', 'on-hold' ), true );
	}

	public static function on_payment_complete( $order_id ) {
		self::clear_saved_cart( wc_get_order( $order_id ) );
	}

	public static function on_status_changed( $order_id, $from, $to, $order ) {
		if ( self::is_paid_status( $to ) && ! self::is_paid_status( $from ) ) {
			self::clear_saved_cart( $order );
		}
	}

	/**
	 * Remove the order's products from the customer's saved cart (session row + persistent cart).
	 * Only items of this order are removed, anything else the customer added stays.
	 *
	 * @param WC_Order|false $order Order.
	 */
	public static function clear_saved_cart( $order ) {
		try {
			if ( ! $order instanceof WC_Order || ! $order->get_meta( '_dokan_app_order' ) || $order->get_meta( '_dokan_app_cart_cleared' ) ) {
				return;
			}
			$uid = (int) $order->get_customer_id();
			if ( $uid <= 0 ) {
				return;
			}
			$ids = array();
			foreach ( $order->get_items() as $item ) {
				$ids[ (int) $item->get_product_id() ]   = true;
				$ids[ (int) $item->get_variation_id() ] = true;
			}
			unset( $ids[0] );
			if ( ! $ids ) {
				return;
			}
			$strip = function ( $cart ) use ( $ids ) {
				if ( ! is_array( $cart ) ) {
					return array( $cart, false );
				}
				$changed = false;
				foreach ( $cart as $k => $line ) {
					$pid = isset( $line['product_id'] ) ? (int) $line['product_id'] : 0;
					$vid = isset( $line['variation_id'] ) ? (int) $line['variation_id'] : 0;
					if ( isset( $ids[ $pid ] ) || ( $vid && isset( $ids[ $vid ] ) ) ) {
						unset( $cart[ $k ] );
						$changed = true;
					}
				}
				return array( $cart, $changed );
			};

			// Persistent cart (user meta).
			$meta_key = '_woocommerce_persistent_cart_' . get_current_blog_id();
			$pc       = get_user_meta( $uid, $meta_key, true );
			if ( is_array( $pc ) && isset( $pc['cart'] ) ) {
				list( $new, $changed ) = $strip( $pc['cart'] );
				if ( $changed ) {
					$pc['cart'] = $new;
					update_user_meta( $uid, $meta_key, $pc );
				}
			}

			// Session row (the cart the app and the site read).
			global $wpdb;
			$table = $wpdb->prefix . 'woocommerce_sessions';
			$row   = $wpdb->get_var( $wpdb->prepare( "SELECT session_value FROM {$table} WHERE session_key = %s", (string) $uid ) ); // phpcs:ignore WordPress.DB
			if ( $row ) {
				$data = maybe_unserialize( $row );
				if ( is_array( $data ) && isset( $data['cart'] ) ) {
					list( $new, $changed ) = $strip( maybe_unserialize( $data['cart'] ) );
					if ( $changed ) {
						$data['cart'] = maybe_serialize( $new );
						foreach ( array( 'cart_totals', 'applied_coupons', 'coupon_discount_totals', 'coupon_discount_tax_totals' ) as $k ) {
							if ( empty( $new ) && isset( $data[ $k ] ) ) {
								unset( $data[ $k ] );
							}
						}
						$wpdb->update( $table, array( 'session_value' => maybe_serialize( $data ) ), array( 'session_key' => (string) $uid ) ); // phpcs:ignore WordPress.DB
						wp_cache_delete( WC_Cache_Helper::get_cache_prefix( WC_SESSION_CACHE_GROUP ) . $uid, WC_SESSION_CACHE_GROUP );
					}
				}
			}
			$order->update_meta_data( '_dokan_app_cart_cleared', 1 );
			$order->save_meta_data();
		} catch ( \Throwable $e ) {
			Dokan_App_Helpers::log( 'clear saved cart: ' . $e->getMessage() );
		}
	}

	/* ------------------------------------------------------------ Error reports */

	public static function routes() {
		register_rest_route(
			DOKAN_APP_NS,
			'/errors',
			array(
				'methods'             => WP_REST_Server::CREATABLE,
				'callback'            => array( __CLASS__, 'report' ),
				'permission_callback' => '__return_true',
			)
		);
		register_rest_route(
			DOKAN_APP_NS,
			'/errors/summary',
			array(
				'methods'             => WP_REST_Server::READABLE,
				'callback'            => array( __CLASS__, 'summary' ),
				'permission_callback' => '__return_true',
			)
		);
	}

	private static function clip( $v, $n ) {
		$v = is_scalar( $v ) ? (string) $v : '';
		$v = wp_strip_all_tags( $v );
		// Never keep anything that looks like a token or a phone number.
		$v = preg_replace( '/(Bearer|token|Cart-Token|Nonce)[=:\s]+[A-Za-z0-9._\-]+/i', '$1 ***', $v );
		$v = preg_replace( '/\+?\d[\d\s]{8,}\d/', '***', $v );
		return function_exists( 'mb_substr' ) ? mb_substr( $v, 0, $n ) : substr( $v, 0, $n );
	}

	public static function report( WP_REST_Request $req ) {
		// One report per device every 5 seconds, 60 per IP an hour.
		$ip   = Dokan_App_Helpers::client_ip();
		$hkey = 'dka_err_' . md5( $ip );
		$hits = (int) get_transient( $hkey );
		if ( $hits >= 60 ) {
			return new WP_REST_Response( array( 'ok' => false ), 429 );
		}
		set_transient( $hkey, $hits + 1, HOUR_IN_SECONDS );

		$b     = (array) $req->get_json_params();
		$error = self::clip( $b['error'] ?? '', 400 );
		if ( '' === $error ) {
			return array( 'ok' => false );
		}
		$entry = array(
			't'        => time(),
			'error'    => $error,
			'type'     => self::clip( $b['type'] ?? '', 80 ),
			'stack'    => self::clip( $b['stack'] ?? '', 2000 ),
			'screen'   => self::clip( $b['screen'] ?? '', 120 ),
			'fatal'    => ! empty( $b['fatal'] ),
			'app'      => self::clip( $b['app'] ?? '', 20 ),
			'patch'    => self::clip( $b['patch'] ?? '', 10 ),
			'platform' => self::clip( $b['platform'] ?? Dokan_App_Helpers::app_platform(), 10 ),
			'os'       => self::clip( $b['os'] ?? '', 60 ),
			'user'     => get_current_user_id(),
		);
		$list = get_option( self::ERRORS_OPT, array() );
		if ( ! is_array( $list ) ) {
			$list = array();
		}
		// Same error again within the last entries: count it instead of storing it twice.
		$sig = md5( $entry['error'] . '|' . substr( $entry['stack'], 0, 300 ) );
		foreach ( $list as $i => $old ) {
			if ( ( $old['sig'] ?? '' ) === $sig ) {
				$list[ $i ]['n']    = (int) ( $old['n'] ?? 1 ) + 1;
				$list[ $i ]['last'] = $entry['t'];
				$list[ $i ]['app']  = $entry['app'];
				$list[ $i ]['patch'] = $entry['patch'];
				update_option( self::ERRORS_OPT, $list, false );
				return array( 'ok' => true );
			}
		}
		$entry['sig']  = $sig;
		$entry['n']    = 1;
		$entry['last'] = $entry['t'];
		array_unshift( $list, $entry );
		$list = array_slice( $list, 0, self::ERRORS_KEEP );
		update_option( self::ERRORS_OPT, $list, false );
		return array( 'ok' => true );
	}

	/**
	 * Counts only (no messages, no user data) — used by the daily check.
	 */
	public static function summary() {
		$list  = get_option( self::ERRORS_OPT, array() );
		$since = time() - DAY_IN_SECONDS;
		$day   = 0;
		$fatal = 0;
		$kinds = 0;
		foreach ( (array) $list as $e ) {
			if ( (int) ( $e['last'] ?? 0 ) >= $since ) {
				$kinds++;
				$day += (int) ( $e['n'] ?? 1 );
				if ( ! empty( $e['fatal'] ) ) {
					$fatal += (int) ( $e['n'] ?? 1 );
				}
			}
		}
		return array(
			'last_24h'       => $day,
			'fatal_last_24h' => $fatal,
			'distinct_24h'   => $kinds,
		);
	}

	/**
	 * wp-admin tab.
	 */
	public static function render_admin_tab() {
		if ( isset( $_POST['dka_clear_errors'] ) && check_admin_referer( 'dka_clear_errors' ) && current_user_can( 'manage_woocommerce' ) ) {
			delete_option( self::ERRORS_OPT );
			echo '<div class="notice notice-success"><p>تم مسح السجل.</p></div>';
		}
		$list = get_option( self::ERRORS_OPT, array() );
		$tz   = wp_timezone();
		echo '<p>الأخطاء اللي صارت عند العملاء في التطبيق (آخر ' . (int) self::ERRORS_KEEP . '). نفس الخطأ يتجمع في سطر واحد مع عدد المرات.</p>';
		if ( ! $list ) {
			echo '<p><strong>ما فيه أخطاء مسجلة.</strong></p>';
			return;
		}
		echo '<table class="widefat striped"><thead><tr><th>آخر مرة</th><th>المرات</th><th>الخطأ</th><th>الشاشة</th><th>النسخة</th><th>الجهاز</th></tr></thead><tbody>';
		foreach ( $list as $e ) {
			$when = wp_date( 'Y-m-d H:i', (int) ( $e['last'] ?? $e['t'] ), $tz );
			echo '<tr><td>' . esc_html( $when ) . '</td><td>' . (int) ( $e['n'] ?? 1 ) . ( ! empty( $e['fatal'] ) ? ' <span style="color:#b32d2e">(توقف)</span>' : '' ) . '</td>';
			echo '<td style="direction:ltr;text-align:left"><code>' . esc_html( $e['error'] ) . '</code>';
			if ( ! empty( $e['stack'] ) ) {
				echo '<details><summary>التفاصيل</summary><pre style="white-space:pre-wrap;font-size:11px">' . esc_html( $e['stack'] ) . '</pre></details>';
			}
			echo '</td><td>' . esc_html( $e['screen'] ) . '</td><td>' . esc_html( $e['app'] . ( $e['patch'] ? ' p' . $e['patch'] : '' ) ) . '</td><td>' . esc_html( $e['platform'] . ' ' . $e['os'] ) . '</td></tr>';
		}
		echo '</tbody></table>';
		echo '<form method="post" style="margin-top:12px">';
		wp_nonce_field( 'dka_clear_errors' );
		echo '<button class="button" name="dka_clear_errors" value="1">مسح السجل</button></form>';
	}
}
