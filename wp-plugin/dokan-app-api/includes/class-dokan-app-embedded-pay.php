<?php
/**
 * Embedded MyFatoorah payment for the app: a Dokan-styled pay page on the store's own domain
 * that shows Apple Pay, STC Pay and the card form (mada / Visa / Mastercard) from MyFatoorah's
 * embedded library, using the SAME MyFatoorah account and API key as the WooCommerce plugin
 * (read from its settings on the server; the key never leaves the server).
 *
 * Flow:
 *   1. App opens  /?dokan_epay=<order>&dokan_app_pay=<signed token>   (signed like "Pay now").
 *   2. Server: InitiateSession → page loads MyFatoorah's embedded form.
 *   3. Customer pays → callback → POST /dokan-app/v1/pay/execute → ExecutePayment(SessionId)
 *      → PaymentURL (bank 3-D Secure / Apple Pay completion) → back to
 *      /?dokan_epay_done=<order>&dokan_app_pay=<token>&paymentId=...
 *   4. Server: GetPaymentStatus with MyFatoorah itself, checks order + amount, marks the order paid,
 *      sends the customer to the order-received page (the app confirms the order there).
 *   Safety net: when the app polls an order that has an embedded invoice and is still unpaid,
 *   the server asks MyFatoorah again (at most every 15 s), so a closed page never loses a payment.
 *
 * If MyFatoorah refuses the session (embedded not enabled yet), the page falls back to the store's
 * normal pay page, so the customer can always pay.
 *
 * @package Dokan_App_API
 */

defined( 'ABSPATH' ) || exit;

class Dokan_App_Embedded_Pay {

	const META_INVOICE = '_dokan_epay_invoice';
	const META_CHECKED = '_dokan_epay_checked';

	public static function init() {
		add_action( 'template_redirect', array( __CLASS__, 'route_page' ), 1 );
		add_action( 'rest_api_init', array( __CLASS__, 'routes' ) );
		add_filter( 'dokan_app_order_detail', array( __CLASS__, 'order_detail' ), 5, 2 );
	}

	/* ------------------------------------------------------------- settings */

	public static function enabled() {
		return (bool) Dokan_App_Helpers::setting( 'embedded_pay' );
	}

	private static function mf() {
		$s = get_option( 'woocommerce_myfatoorah_v2_settings', array() );
		$s = is_array( $s ) ? $s : array();
		$test = isset( $s['testMode'] ) && 'yes' === $s['testMode'];
		return array(
			'key'    => isset( $s['apiKey'] ) ? trim( (string) $s['apiKey'] ) : '',
			'test'   => $test,
			'api'    => $test ? 'https://apitest.myfatoorah.com' : 'https://api-sa.myfatoorah.com',
			'script' => $test ? 'https://demo.myfatoorah.com/payment/v1/session.js' : 'https://sa.myfatoorah.com/payment/v1/session.js',
		);
	}

	/**
	 * Call MyFatoorah. Returns the decoded body or WP_Error.
	 */
	private static function call( $path, $body ) {
		$mf = self::mf();
		if ( '' === $mf['key'] ) {
			return new WP_Error( 'no_key', 'MyFatoorah API key is not set in the WooCommerce plugin.' );
		}
		$res = wp_remote_post(
			$mf['api'] . $path,
			array(
				'timeout' => 25,
				'headers' => array(
					'Authorization' => 'Bearer ' . $mf['key'],
					'Content-Type'  => 'application/json',
				),
				'body'    => wp_json_encode( $body ),
			)
		);
		if ( is_wp_error( $res ) ) {
			return $res;
		}
		$json = json_decode( wp_remote_retrieve_body( $res ), true );
		if ( ! is_array( $json ) || empty( $json['IsSuccess'] ) ) {
			$msg = is_array( $json ) && ! empty( $json['Message'] ) ? $json['Message'] : 'HTTP ' . wp_remote_retrieve_response_code( $res );
			if ( is_array( $json ) && ! empty( $json['ValidationErrors'] ) ) {
				$msg .= ' — ' . wp_json_encode( $json['ValidationErrors'], JSON_UNESCAPED_UNICODE );
			}
			return new WP_Error( 'mf_error', $msg );
		}
		return $json;
	}

	/**
	 * Start a payment session. Signed-in customers get "save card" and see their saved cards
	 * (MyFatoorah keeps the cards, tied to this customer id; nothing is stored on the store).
	 * If the account doesn't allow saved cards, start a plain session instead.
	 */
	private static function session( $customer_id ) {
		if ( $customer_id > 0 ) {
			$r = self::call( '/v2/InitiateSession', array( 'CustomerIdentifier' => 'dokan-' . $customer_id, 'SaveToken' => true ) );
			if ( ! is_wp_error( $r ) && ! empty( $r['Data']['SessionId'] ) ) {
				return $r;
			}
			Dokan_App_Helpers::log( 'epay: saved cards session refused: ' . ( is_wp_error( $r ) ? $r->get_error_message() : 'no session' ) );
		}
		return self::call( '/v2/InitiateSession', array( 'CustomerIdentifier' => 'dokan-' . max( 0, (int) $customer_id ) ) );
	}

	/** Quick health check for the settings page (cached 10 minutes). */
	public static function health() {
		$cached = get_transient( 'dokan_epay_health' );
		if ( false !== $cached ) {
			return $cached;
		}
		$r   = self::call( '/v2/InitiateSession', array( 'CustomerIdentifier' => 'dokan-health' ) );
		$out = is_wp_error( $r ) ? 'error: ' . $r->get_error_message() : 'ok';
		if ( ! is_wp_error( $r ) ) {
			$t   = self::call( '/v2/InitiateSession', array( 'CustomerIdentifier' => 'dokan-health', 'SaveToken' => true ) );
			$out .= is_wp_error( $t ) ? ' · حفظ البطاقة غير متاح: ' . $t->get_error_message() : ' · حفظ البطاقة: ok';
		}
		set_transient( 'dokan_epay_health', $out, 600 );
		return $out;
	}

	private static function money( $v ) {
		return rtrim( rtrim( number_format( (float) $v, 2, '.', '' ), '0' ), '.' );
	}

	/* --------------------------------------------------------------- tokens */

	/** Signed page URL for an order (same signature as the "Pay now" link). */
	public static function page_url( $order ) {
		$token = Dokan_App_Reliability::token( $order );
		return add_query_arg( array( 'dokan_epay' => $order->get_id(), Dokan_App_Reliability::PAY_PARAM => $token ), home_url( '/' ) );
	}

	public static function order_detail( $out, $order ) {
		try {
			self::refresh_status( $order );
			if ( self::enabled() && 'myfatoorah_v2' === $order->get_payment_method() && Dokan_App_Reliability::payable( $order ) ) {
				$out['epay_url'] = self::page_url( $order );
			}
			if ( $order->is_paid() && isset( $out['status'] ) && $out['status'] !== $order->get_status() ) {
				$out['status'] = $order->get_status();
			}
		} catch ( \Throwable $e ) {
			Dokan_App_Helpers::log( 'epay detail: ' . $e->getMessage() );
		}
		return $out;
	}

	/* ------------------------------------------------------------- the page */

	public static function route_page() {
		if ( isset( $_GET['dokan_epay_done'] ) ) { // phpcs:ignore WordPress.Security.NonceVerification
			self::done( absint( $_GET['dokan_epay_done'] ) ); // phpcs:ignore WordPress.Security.NonceVerification
			exit;
		}
		// Admin-only preview of the page (1 SAR, the pay button can't complete: no real order).
		if ( isset( $_GET['dokan_epay_preview'] ) && current_user_can( 'manage_woocommerce' ) ) { // phpcs:ignore WordPress.Security.NonceVerification
			nocache_headers();
			$demo = new WC_Order();
			$demo->set_currency( 'SAR' );
			$demo->set_total( 1 );
			$session = self::session( get_current_user_id() );
			if ( is_wp_error( $session ) ) {
				self::message_page( 'تعذّر بدء الجلسة', $session->get_error_message() );
			} else {
				self::pay_page( $demo, $session['Data'], home_url( '/' ) );
			}
			exit;
		}
		if ( ! isset( $_GET['dokan_epay'] ) ) { // phpcs:ignore WordPress.Security.NonceVerification
			return;
		}
		$order_id = absint( $_GET['dokan_epay'] ); // phpcs:ignore WordPress.Security.NonceVerification
		$order    = wc_get_order( $order_id );
		nocache_headers();
		if ( $order && $order->is_paid() ) {
			wp_safe_redirect( $order->get_checkout_order_received_url() );
			exit;
		}
		if ( ! $order || ! Dokan_App_Reliability::valid_link( $order_id ) ) {
			self::message_page( 'الرابط انتهى', 'ارجع للتطبيق وافتح الطلب من «طلباتي» واضغط «ادفع الآن».' );
			exit;
		}
		$fallback = add_query_arg( Dokan_App_Reliability::PAY_PARAM, Dokan_App_Reliability::token( $order ), $order->get_checkout_payment_url() );
		if ( ! self::enabled() ) {
			wp_safe_redirect( $fallback );
			exit;
		}
		$session = self::session( (int) $order->get_customer_id() );
		if ( is_wp_error( $session ) || empty( $session['Data']['SessionId'] ) ) {
			Dokan_App_Helpers::log( 'epay session failed for #' . $order_id . ': ' . ( is_wp_error( $session ) ? $session->get_error_message() : 'no session' ) );
			wp_safe_redirect( $fallback );
			exit;
		}
		self::pay_page( $order, $session['Data'], $fallback );
		exit;
	}

	private static function head( $title ) {
		?><!doctype html>
<html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta name="robots" content="noindex,nofollow">
<title><?php echo esc_html( $title ); ?></title>
<link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
<link href="https://fonts.googleapis.com/css2?family=IBM+Plex+Sans+Arabic:wght@400;600;700&display=swap" rel="stylesheet">
<style>
:root{--ink:#121212;--muted:#6E6E6E;--line:#EFEFEF;--soft:#F6F6F6;--sale:#D2381A;--brand:#0E4A43;--wash:#EEF5F3}
*{box-sizing:border-box}html,body{margin:0;background:#fff;color:var(--ink);font-family:"IBM Plex Sans Arabic",system-ui,sans-serif;-webkit-text-size-adjust:100%}
.wrap{max-width:520px;margin:0 auto;padding:16px 16px 40px}
.brand{display:flex;align-items:center;justify-content:space-between;padding:4px 0 14px}
.brand img{height:34px}.brand span{font-size:13px;color:var(--muted)}
.total{border-bottom:8px solid var(--soft);margin:0 -16px;padding:4px 16px 16px}
.total small{display:block;color:var(--muted);font-size:13px}
.total b{font-size:32px;font-weight:700;letter-spacing:-.5px}.total b i{font-style:normal;font-size:15px;margin-inline-start:4px}
.items{font-size:13px;color:var(--muted);margin-top:4px;line-height:1.6}
h2{font-size:16px;margin:18px 0 10px}
#embedded-payment{min-height:220px}
.note{display:flex;gap:8px;align-items:center;background:var(--wash);color:var(--brand);font-size:12.5px;font-weight:600;padding:9px 12px;border-radius:6px;margin-top:16px}
.err{display:none;background:#FDECEA;color:#8A1C0B;font-size:14px;padding:12px;border-radius:6px;margin-top:12px;line-height:1.6}
.busy{display:none;position:fixed;inset:0;background:rgba(255,255,255,.92);align-items:center;justify-content:center;flex-direction:column;gap:14px;font-weight:600;z-index:9}
.spin{width:34px;height:34px;border:3px solid var(--line);border-top-color:var(--ink);border-radius:50%;animation:s 1s linear infinite}@keyframes s{to{transform:rotate(360deg)}}
.alt{display:block;text-align:center;margin-top:22px;color:var(--muted);font-size:13px}
.btn{display:block;text-align:center;background:var(--ink);color:#fff;text-decoration:none;font-weight:700;padding:14px;border-radius:4px;margin-top:20px}
</style></head><body><?php
	}

	private static function message_page( $title, $text ) {
		status_header( 200 );
		self::head( $title );
		echo '<div class="wrap" style="text-align:center;padding-top:80px"><h2 style="font-size:20px">' . esc_html( $title ) . '</h2><p style="color:#6E6E6E;line-height:1.7">' . esc_html( $text ) . '</p></div></body></html>';
	}

	private static function pay_page( $order, $data, $fallback ) {
		$mf     = self::mf();
		$token  = Dokan_App_Reliability::token( $order );
		$total  = (float) $order->get_total();
		$names  = array();
		foreach ( $order->get_items() as $it ) {
			$names[] = $it->get_name() . ' × ' . $it->get_quantity();
		}
		$failed = ! empty( $_GET['failed'] ); // phpcs:ignore WordPress.Security.NonceVerification
		$config = array(
			'sessionId'      => (string) $data['SessionId'],
			'countryCode'    => (string) ( $data['CountryCode'] ?? 'SAU' ),
			'currencyCode'   => $order->get_currency() ? $order->get_currency() : 'SAR',
			'amount'         => number_format( $total, 2, '.', '' ),
			'containerId'    => 'embedded-payment',
			'paymentOptions' => array( 'ApplePay', 'Card', 'STCPay' ),
			'language'       => 'ar',
			'settings'       => array(
				'applePay' => array(
					'language' => 'ar',
					'style'    => array( 'button' => array( 'height' => '48px', 'type' => 'pay', 'borderRadius' => '6px' ) ),
				),
				'card'     => array(
					'style' => array(
						'cardHeight' => '190px',
						'input'     => array(
							'fontSize'     => '15px',
							'inputHeight'  => '46px',
							'borderColor'  => '#D9D9D9',
							'borderRadius' => '6px',
							'placeHolder'  => array(
								'holderName'   => 'الاسم على البطاقة',
								'cardNumber'   => 'رقم البطاقة',
								'expiryDate'   => 'شهر / سنة',
								'securityCode' => 'CVV',
							),
						),
						'label'     => array( 'display' => false ),
						'text'      => array(
							'saveCard'    => 'احفظ البطاقة للدفع بسرعة المرة الجاية',
							'addCard'     => 'استخدم بطاقة ثانية',
							'deleteAlert' => array(
								'title'   => 'حذف البطاقة',
								'message' => 'متأكد تبي تحذف هذي البطاقة؟',
								'confirm' => 'احذف',
								'cancel'  => 'إلغاء',
							),
						),
						'button'    => array(
							'textContent'     => 'ادفع ' . self::money( (float) $order->get_total() ) . ' ر.س',
							'fontSize'        => '16px',
							'color'           => '#ffffff',
							'backgroundColor' => '#121212',
							'height'          => '50px',
							'borderRadius'    => '6px',
							'width'           => '100%',
							'margin'          => '14px 0 22px',
						),
						'separator' => array(
							'textContent' => 'أو ادفع بالبطاقة (مدى، فيزا، ماستركارد)',
							'fontSize'    => '13px',
							'color'       => '#6E6E6E',
							'lineColor'   => '#EFEFEF',
						),
					),
				),
				'stcPay'   => array(
					'style' => array( 'button' => array( 'borderRadius' => '6px', 'height' => '48px' ) ),
				),
			),
		);
		status_header( 200 );
		self::head( 'الدفع · طلب #' . $order->get_order_number() );
		$logo = Dokan_App_Helpers::store_logo_url();
		?>
<div class="wrap">
	<div class="brand"><img src="<?php echo esc_url( $logo ); ?>" alt="<?php echo esc_attr( Dokan_App_Helpers::store_name() ); ?>" onerror="this.style.display='none'"><span>طلب #<?php echo esc_html( $order->get_order_number() ); ?></span></div>
	<div class="total"><small>المبلغ المطلوب</small><b><?php echo esc_html( self::money( $total ) ); ?><i>ر.س</i></b>
		<div class="items"><?php echo esc_html( wp_trim_words( implode( ' · ', $names ), 22, '…' ) ); ?></div></div>
	<h2>اختر طريقة الدفع</h2>
	<div class="err" id="err" <?php echo $failed ? 'style="display:block"' : ''; ?>>ما تمت العملية. تأكد من بيانات البطاقة أو جرّب طريقة ثانية.</div>
	<div id="embedded-payment"></div>
	<div class="note"><svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2"><path d="M6 11h12v9H6zM8 11V8a4 4 0 0 1 8 0v3"/></svg>دفع آمن ومشفّر عبر ماي فاتورة. ما نحفظ بيانات بطاقتك.</div>
	<a class="alt" href="<?php echo esc_url( $fallback ); ?>">مشكلة في الدفع؟ استخدم صفحة الدفع العادية</a>
</div>
<div class="busy" id="busy"><div class="spin"></div><div>جاري تأكيد الدفع…</div></div>
<script src="<?php echo esc_url( $mf['script'] ); ?>"></script>
<script>
(function(){
	var cfg = <?php echo wp_json_encode( $config ); ?>;
	var execUrl = <?php echo wp_json_encode( rest_url( DOKAN_APP_NS . '/pay/execute' ) ); ?>;
	var order = <?php echo (int) $order->get_id(); ?>, token = <?php echo wp_json_encode( $token ); ?>;
	var fallback = <?php echo wp_json_encode( $fallback ); ?>;
	function err(t){var e=document.getElementById('err');e.textContent=t;e.style.display='block';document.getElementById('busy').style.display='none';window.scrollTo(0,0);}
	cfg.callback = function(r){
		if(!r || !r.isSuccess){ err('ما تمت العملية. جرّب مرة ثانية أو اختر طريقة ثانية.'); return; }
		document.getElementById('busy').style.display='flex';
		fetch(execUrl,{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({order:order,token:token,sessionId:r.sessionId})})
			.then(function(x){return x.json();})
			.then(function(d){ if(d && d.url){ window.location.href=d.url; } else { err((d&&d.message)||'تعذّر إكمال الدفع. جرّب مرة ثانية.'); } })
			.catch(function(){ err('انقطع الاتصال. تأكد من الإنترنت وجرّب مرة ثانية.'); });
	};
	try { myfatoorah.init(cfg); } catch(e) { window.location.href = fallback; }
})();
</script>
</body></html>
		<?php
	}

	/* ----------------------------------------------------------- REST: execute */

	public static function routes() {
		register_rest_route(
			DOKAN_APP_NS,
			'/pay/execute',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'execute' ),
				'permission_callback' => '__return_true', // Checked with the signed order token below.
			)
		);
	}

	public static function execute( WP_REST_Request $req ) {
		$order_id = absint( $req->get_param( 'order' ) );
		$token    = sanitize_text_field( (string) $req->get_param( 'token' ) );
		$session  = sanitize_text_field( (string) $req->get_param( 'sessionId' ) );
		$order    = wc_get_order( $order_id );
		if ( ! $order || '' === $session || ! Dokan_App_Reliability::check_token( $order, $token ) || ! Dokan_App_Reliability::payable( $order ) ) {
			return new WP_REST_Response( array( 'message' => 'الطلب غير متاح للدفع. ارجع للتطبيق وافتحه من «طلباتي».' ), 403 );
		}
		$back = add_query_arg( array( 'dokan_epay_done' => $order_id, Dokan_App_Reliability::PAY_PARAM => $token ), home_url( '/' ) );
		$name = trim( $order->get_billing_first_name() . ' ' . $order->get_billing_last_name() );
		$body = array(
			'SessionId'          => $session,
			'InvoiceValue'       => round( (float) $order->get_total(), 2 ),
			'DisplayCurrencyIso' => $order->get_currency() ? $order->get_currency() : 'SAR',
			'CallBackUrl'        => $back,
			'ErrorUrl'           => $back,
			'Language'           => 'ar',
			'CustomerName'       => '' !== $name ? $name : 'عميل ' . Dokan_App_Helpers::store_short(),
			'CustomerReference'  => (string) $order_id,
			'UserDefinedField'   => 'dokan-app-epay',
		);
		if ( is_email( $order->get_billing_email() ) ) {
			$body['CustomerEmail'] = $order->get_billing_email();
		}
		$r = self::call( '/v2/ExecutePayment', $body );
		if ( is_wp_error( $r ) || empty( $r['Data']['PaymentURL'] ) ) {
			$msg = is_wp_error( $r ) ? $r->get_error_message() : 'no PaymentURL';
			$order->add_order_note( 'ماي فاتورة (الدفع المدمج): تعذّر بدء العملية — ' . $msg );
			return new WP_REST_Response( array( 'message' => 'تعذّر إكمال الدفع. جرّب مرة ثانية أو اختر طريقة ثانية.' ), 400 );
		}
		if ( ! empty( $r['Data']['InvoiceId'] ) ) {
			$order->update_meta_data( self::META_INVOICE, (string) $r['Data']['InvoiceId'] );
			$order->save();
		}
		return new WP_REST_Response( array( 'url' => esc_url_raw( $r['Data']['PaymentURL'] ) ), 200 );
	}

	/* ------------------------------------------------------- confirm payment */

	/**
	 * Ask MyFatoorah for the status and mark the order paid when it is. Returns true when paid.
	 */
	private static function confirm( $order, $key, $key_type ) {
		$r = self::call( '/v2/GetPaymentStatus', array( 'Key' => (string) $key, 'KeyType' => $key_type ) );
		if ( is_wp_error( $r ) || empty( $r['Data'] ) ) {
			return false;
		}
		$d = $r['Data'];
		if ( (string) ( $d['CustomerReference'] ?? '' ) !== (string) $order->get_id() ) {
			Dokan_App_Helpers::log( 'epay: reference mismatch for #' . $order->get_id() );
			return false;
		}
		if ( 'Paid' !== ( $d['InvoiceStatus'] ?? '' ) ) {
			return false;
		}
		$value = (float) ( $d['InvoiceValue'] ?? 0 );
		if ( $value + 0.01 < (float) $order->get_total() ) {
			$order->add_order_note( 'ماي فاتورة (الدفع المدمج): المبلغ المدفوع ' . $value . ' أقل من إجمالي الطلب، ما تم تأكيد الطلب.' );
			return false;
		}
		if ( ! $order->is_paid() ) {
			$tx = '';
			foreach ( (array) ( $d['InvoiceTransactions'] ?? array() ) as $t ) {
				if ( ! empty( $t['TransactionId'] ) ) {
					$tx = (string) $t['TransactionId'];
				}
				if ( ! empty( $t['PaymentGateway'] ) ) {
					$gw = (string) $t['PaymentGateway'];
				}
			}
			$order->payment_complete( $tx ? $tx : (string) ( $d['InvoiceId'] ?? '' ) );
			$order->add_order_note( 'تم الدفع من التطبيق (الدفع المدمج، ماي فاتورة) — فاتورة ' . ( $d['InvoiceId'] ?? '' ) . ( ! empty( $gw ) ? ' · ' . $gw : '' ) );
		}
		return true;
	}

	private static function done( $order_id ) {
		nocache_headers();
		$order = wc_get_order( $order_id );
		$token = isset( $_GET[ Dokan_App_Reliability::PAY_PARAM ] ) ? sanitize_text_field( wp_unslash( $_GET[ Dokan_App_Reliability::PAY_PARAM ] ) ) : ''; // phpcs:ignore WordPress.Security.NonceVerification
		if ( ! $order || ! Dokan_App_Reliability::check_token( $order, $token, false ) ) {
			self::message_page( 'الرابط غير صالح', 'ارجع للتطبيق وتأكد من طلبك في «طلباتي».' );
			return;
		}
		$payment_id = isset( $_GET['paymentId'] ) ? sanitize_text_field( wp_unslash( $_GET['paymentId'] ) ) : ''; // phpcs:ignore WordPress.Security.NonceVerification
		$paid       = $order->is_paid() || ( '' !== $payment_id && self::confirm( $order, $payment_id, 'PaymentId' ) );
		if ( $paid ) {
			wp_safe_redirect( $order->get_checkout_order_received_url() );
			return;
		}
		$again = add_query_arg( array( 'dokan_epay' => $order_id, Dokan_App_Reliability::PAY_PARAM => $token, 'failed' => 1 ), home_url( '/' ) );
		wp_safe_redirect( $again );
	}

	/** Safety net used when the app polls the order. */
	private static function refresh_status( $order ) {
		if ( ! $order instanceof WC_Order || $order->is_paid() ) {
			return;
		}
		$invoice = (string) $order->get_meta( self::META_INVOICE );
		if ( '' === $invoice ) {
			return;
		}
		$last = (int) $order->get_meta( self::META_CHECKED );
		if ( time() - $last < 15 ) {
			return;
		}
		$order->update_meta_data( self::META_CHECKED, time() );
		$order->save();
		self::confirm( $order, $invoice, 'InvoiceId' );
	}
}
Dokan_App_Embedded_Pay::init();
