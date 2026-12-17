<?php
/**
 * Apple Pay domain verification: serves /.well-known/apple-developer-merchantid-domain-association
 * from a copy kept in the database, fetched by the server from the link the payment provider sent.
 *
 * @package Dokan_App_API
 */

defined( 'ABSPATH' ) || exit;

class Dokan_App_ApplePay {

	const OPT  = 'dokan_app_applepay_assoc';
	const PATH = '/.well-known/apple-developer-merchantid-domain-association';

	public static function init() {
		add_action( 'init', array( __CLASS__, 'serve' ), 0 );
		add_action( 'admin_post_dokan_app_applepay', array( __CLASS__, 'save' ) );
		add_action( 'admin_post_dokan_app_applepay_register', array( __CLASS__, 'register' ) );
	}

	public static function serve() {
		$uri = isset( $_SERVER['REQUEST_URI'] ) ? strtok( (string) wp_unslash( $_SERVER['REQUEST_URI'] ), '?' ) : ''; // phpcs:ignore
		if ( self::PATH !== rtrim( (string) $uri, '/' ) && self::PATH . '.txt' !== $uri ) {
			return;
		}
		$f = (string) get_option( self::OPT, '' );
		if ( '' === $f ) {
			return;
		}
		do_action( 'litespeed_control_set_nocache', 'apple pay domain file' );
		nocache_headers();
		header( 'Content-Type: text/plain; charset=utf-8' );
		echo $f; // phpcs:ignore WordPress.Security.EscapeOutput -- verbatim file Apple checks byte for byte.
		exit;
	}

	/** Admin: download the file from the provider's link (server side) and keep it. */
	public static function save() {
		if ( ! current_user_can( 'manage_woocommerce' ) || ! check_admin_referer( 'dokan_app_applepay' ) ) {
			wp_die( 'غير مسموح' );
		}
		$url = isset( $_POST['url'] ) ? esc_url_raw( wp_unslash( $_POST['url'] ) ) : '';
		$msg = 'fail';
		if ( $url && 0 === strpos( $url, 'https://' ) ) {
			$res  = wp_remote_get( $url, array( 'timeout' => 20 ) );
			$body = is_wp_error( $res ) ? '' : trim( (string) wp_remote_retrieve_body( $res ) );
			if ( 200 === (int) wp_remote_retrieve_response_code( $res ) && strlen( $body ) > 100 && preg_match( '/^[0-9A-Fa-f]+$/', $body ) ) {
				update_option( self::OPT, $body, false );
				$msg = 'ok:' . substr( hash( 'sha256', $body ), 0, 12 );
			}
		}
		update_option( 'dokan_app_applepay_status', $msg, false );
		wp_safe_redirect( admin_url( 'admin.php?page=' . Dokan_App_Admin::SLUG . '&tab=settings#applepay' ) );
		exit;
	}

	/** Admin: register this site's domain for Apple Pay with MyFatoorah (with the store's own API key, server side). */
	public static function register() {
		if ( ! current_user_can( 'manage_woocommerce' ) || ! check_admin_referer( 'dokan_app_applepay_register' ) ) {
			wp_die( 'غير مسموح' );
		}
		$msg = 'no-myfatoorah';
		if ( class_exists( 'Dokan_App_Embedded_Pay' ) ) {
			$r = Dokan_App_Embedded_Pay::call( '/v2/RegisterApplePayDomain', array( 'DomainName' => Dokan_App_Helpers::store_host() ) );
			if ( is_wp_error( $r ) ) {
				$msg = 'error: ' . $r->get_error_message();
			} else {
				$ok  = ! empty( $r['IsSuccess'] );
				$msg = ( $ok ? 'registered: ' : 'failed: ' ) . substr( wp_json_encode( $r['Message'] ?? ( $r['ValidationErrors'] ?? '' ), JSON_UNESCAPED_UNICODE ), 0, 200 );
			}
		}
		update_option( 'dokan_app_applepay_reg', $msg, false );
		wp_safe_redirect( admin_url( 'admin.php?page=' . Dokan_App_Admin::SLUG . '&tab=settings#applepay' ) );
		exit;
	}

	/** Small form for the settings page. */
	public static function render_form() {
		$has = '' !== (string) get_option( self::OPT, '' );
		$st  = (string) get_option( 'dokan_app_applepay_status', '' );
		?>
		<h2 id="applepay">ملف توثيق الدومين لـ Apple Pay</h2>
		<p class="description">يُعرض على <code dir="ltr"><?php echo esc_html( home_url( self::PATH ) ); ?></code>. <?php echo $has ? '✅ موجود' : '— غير موجود'; ?> <?php echo $st ? '<code dir="ltr">' . esc_html( $st ) . '</code>' : ''; ?></p>
		<form method="post" action="<?php echo esc_url( admin_url( 'admin-post.php' ) ); ?>">
			<input type="hidden" name="action" value="dokan_app_applepay">
			<?php wp_nonce_field( 'dokan_app_applepay' ); ?>
			<input type="url" name="url" class="large-text" dir="ltr" placeholder="رابط الملف من رسالة ماي فاتورة" required>
			<?php submit_button( 'تحميل الملف للموقع', 'secondary', 'submit', false ); ?>
		</form>
		<?php if ( $has ) : ?>
		<form method="post" action="<?php echo esc_url( admin_url( 'admin-post.php' ) ); ?>" style="margin-top:8px">
			<input type="hidden" name="action" value="dokan_app_applepay_register">
			<?php wp_nonce_field( 'dokan_app_applepay_register' ); ?>
			<?php submit_button( 'تسجيل الدومين في ماي فاتورة', 'secondary', 'submit', false ); ?>
			<?php $rg = (string) get_option( 'dokan_app_applepay_reg', '' ); echo $rg ? ' <code dir="ltr">' . esc_html( $rg ) . '</code>' : ''; ?>
		</form>
		<?php endif; ?>
		<?php
	}
}
