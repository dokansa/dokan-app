<?php
/**
 * Favourites kept on the customer's account, and «نبّهني» alerts: back in stock and price drop.
 *
 * - Favourites: user meta (list of product ids), so they follow the customer to a new phone.
 * - Alerts: user meta per customer + a product-meta index of who is waiting, so a stock or
 *   price change only reads that product's own list. Each alert fires once and is removed.
 *
 * @package Dokan_App_API
 */

defined( 'ABSPATH' ) || exit;

class Dokan_App_Wishlist {

	const META_FAVS    = 'dokan_app_favorites';
	const META_ALERTS  = 'dokan_app_alerts';        // user: [ product_id => [ type => price_at_subscribe ] ].
	const META_WAITING = '_dokan_app_alert_users';  // product: [ user_id, … ].
	const MAX_FAVS     = 300;

	public static function init() {
		add_action( 'rest_api_init', array( __CLASS__, 'routes' ) );
		add_action( 'woocommerce_product_set_stock_status', array( __CLASS__, 'on_stock_status' ), 20, 3 );
		add_action( 'woocommerce_variation_set_stock_status', array( __CLASS__, 'on_stock_status' ), 20, 3 );
		add_action( 'woocommerce_update_product', array( __CLASS__, 'on_product_saved' ), 20, 1 );
	}

	public static function routes() {
		$ns   = DOKAN_APP_NS;
		$auth = array( 'Dokan_App_REST', 'permission_user' );
		register_rest_route(
			$ns,
			'/favorites',
			array(
				array(
					'methods'             => WP_REST_Server::READABLE,
					'callback'            => array( __CLASS__, 'get_favs' ),
					'permission_callback' => $auth,
				),
				array(
					'methods'             => WP_REST_Server::CREATABLE,
					'callback'            => array( __CLASS__, 'set_favs' ),
					'permission_callback' => $auth,
				),
			)
		);
		register_rest_route(
			$ns,
			'/alerts',
			array(
				array(
					'methods'             => WP_REST_Server::READABLE,
					'callback'            => array( __CLASS__, 'get_alerts' ),
					'permission_callback' => $auth,
				),
				array(
					'methods'             => WP_REST_Server::CREATABLE,
					'callback'            => array( __CLASS__, 'set_alert' ),
					'permission_callback' => $auth,
				),
			)
		);
	}

	// ---- Favourites ----------------------------------------------------------------------

	private static function favs( $uid ) {
		$f = get_user_meta( $uid, self::META_FAVS, true );
		return is_array( $f ) ? array_values( array_unique( array_map( 'absint', $f ) ) ) : array();
	}

	public static function get_favs() {
		return rest_ensure_response( array( 'ids' => self::favs( get_current_user_id() ) ) );
	}

	/**
	 * Body: { add: [ids], remove: [ids] } — or { ids: [ids], merge: true } to merge a guest's
	 * on-phone list into the account after login.
	 */
	public static function set_favs( WP_REST_Request $req ) {
		$uid  = get_current_user_id();
		$list = self::favs( $uid );
		$clean = function ( $v ) {
			return array_values( array_filter( array_map( 'absint', (array) $v ) ) );
		};
		$add    = $clean( $req->get_param( 'add' ) );
		$remove = $clean( $req->get_param( 'remove' ) );
		$ids    = $req->get_param( 'ids' );
		if ( null !== $ids ) {
			$add = array_merge( $add, $clean( $ids ) );
		}
		// Newest first, no duplicates, capped.
		$list = array_values( array_diff( array_unique( array_merge( array_reverse( $add ), $list ) ), $remove ) );
		$list = array_slice( $list, 0, self::MAX_FAVS );
		update_user_meta( $uid, self::META_FAVS, $list );
		return rest_ensure_response( array( 'ids' => $list ) );
	}

	// ---- Alerts ---------------------------------------------------------------------------

	private static function alerts( $uid ) {
		$a = get_user_meta( $uid, self::META_ALERTS, true );
		return is_array( $a ) ? $a : array();
	}

	public static function get_alerts() {
		$out = array();
		foreach ( self::alerts( get_current_user_id() ) as $pid => $types ) {
			$out[] = array(
				'product_id' => (int) $pid,
				'stock'      => isset( $types['stock'] ),
				'price'      => isset( $types['price'] ),
			);
		}
		return rest_ensure_response( array( 'alerts' => $out ) );
	}

	/** Body: { product_id, type: stock|price, on: bool }. */
	public static function set_alert( WP_REST_Request $req ) {
		$uid  = get_current_user_id();
		$pid  = absint( $req->get_param( 'product_id' ) );
		$type = 'price' === $req->get_param( 'type' ) ? 'price' : 'stock';
		$on   = false !== filter_var( $req->get_param( 'on' ) ?? true, FILTER_VALIDATE_BOOLEAN, FILTER_NULL_ON_FAILURE );
		$p    = $pid ? wc_get_product( $pid ) : null;
		if ( ! $p ) {
			return Dokan_App_Helpers::error( 'dokan_app_no_product', 'المنتج غير موجود.', 404 );
		}
		$all = self::alerts( $uid );
		if ( $on ) {
			$all[ $pid ][ $type ] = (float) $p->get_price();
			self::waiting_add( $pid, $uid );
		} else {
			unset( $all[ $pid ][ $type ] );
			if ( empty( $all[ $pid ] ) ) {
				unset( $all[ $pid ] );
				self::waiting_remove( $pid, $uid );
			}
		}
		update_user_meta( $uid, self::META_ALERTS, $all );
		return rest_ensure_response(
			array(
				'product_id' => $pid,
				'stock'      => isset( $all[ $pid ]['stock'] ),
				'price'      => isset( $all[ $pid ]['price'] ),
			)
		);
	}

	private static function waiting( $pid ) {
		$w = get_post_meta( $pid, self::META_WAITING, true );
		return is_array( $w ) ? array_values( array_unique( array_map( 'absint', $w ) ) ) : array();
	}

	private static function waiting_add( $pid, $uid ) {
		$w   = self::waiting( $pid );
		$w[] = $uid;
		update_post_meta( $pid, self::META_WAITING, array_values( array_unique( $w ) ) );
	}

	private static function waiting_remove( $pid, $uid ) {
		$w = array_values( array_diff( self::waiting( $pid ), array( $uid ) ) );
		if ( $w ) {
			update_post_meta( $pid, self::META_WAITING, $w );
		} else {
			delete_post_meta( $pid, self::META_WAITING );
		}
	}

	// ---- Firing -------------------------------------------------------------------------------

	/** Back in stock: everyone waiting with a «stock» alert gets one notification. */
	public static function on_stock_status( $product_id, $status, $product = null ) {
		if ( 'instock' !== $status ) {
			return;
		}
		$pid = $product && $product->get_parent_id() ? $product->get_parent_id() : (int) $product_id;
		self::fire( $pid, 'stock' );
	}

	/** Price drop: anyone whose «price» alert was set at a higher price. */
	public static function on_product_saved( $product_id ) {
		self::fire( (int) $product_id, 'price' );
	}

	private static function fire( $pid, $type ) {
		$users = self::waiting( $pid );
		if ( ! $users || ! class_exists( 'Dokan_App_Push' ) ) {
			return;
		}
		$p = wc_get_product( $pid );
		if ( ! $p || 'publish' !== $p->get_status() ) {
			return;
		}
		$now  = (float) $p->get_price();
		$name = wp_strip_all_tags( $p->get_name() );
		foreach ( $users as $uid ) {
			$all = self::alerts( $uid );
			if ( ! isset( $all[ $pid ][ $type ] ) ) {
				continue;
			}
			if ( 'price' === $type ) {
				$was = (float) $all[ $pid ]['price'];
				if ( ! ( $now > 0 && $now < $was ) || ! $p->is_in_stock() ) {
					continue;
				}
				$title = 'نزل السعر! ⬇️';
				$body  = $name . ' صار بـ ' . wp_strip_all_tags( html_entity_decode( wc_price( $now ) ) ) . ' بدل ' . wp_strip_all_tags( html_entity_decode( wc_price( $was ) ) );
			} else {
				$title = 'رجع المنتج اللي تنتظره 🎉';
				$body  = $name . ' متوفر الحين — اطلبه قبل ما يخلص.';
			}
			// One notification per customer per product per day, even if stock and price both change.
			$key = 'dokan_app_alerted_' . $uid . '_' . $pid;
			if ( ! get_transient( $key ) ) {
				set_transient( $key, 1, DAY_IN_SECONDS );
				Dokan_App_Push::send_to_user( $uid, $title, $body, array( 'type' => 'reminder', 'product_id' => (string) $pid ) );
			}
			unset( $all[ $pid ][ $type ] );
			if ( empty( $all[ $pid ] ) ) {
				unset( $all[ $pid ] );
				self::waiting_remove( $pid, $uid );
			}
			update_user_meta( $uid, self::META_ALERTS, $all );
		}
	}
}
