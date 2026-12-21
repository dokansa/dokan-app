<?php
/**
 * Admin: settings page (WooCommerce → تطبيق دكان), broadcast form, orders list badge.
 *
 * @package Dokan_App_API
 */

if ( ! defined( 'ABSPATH' ) ) {
	exit;
}

class Dokan_App_Admin {

	const SLUG = 'dokan-app';

	/**
	 * Hooks.
	 */
	public static function init() {
		add_action( 'admin_menu', array( __CLASS__, 'menu' ), 60 );
		add_action( 'admin_post_dokan_app_save_settings', array( __CLASS__, 'save_settings' ) );
		add_action( 'admin_post_dokan_app_broadcast', array( __CLASS__, 'broadcast' ) );
		add_action( 'admin_post_dokan_app_test_push', array( __CLASS__, 'test_push' ) );
		add_action( 'admin_post_dokan_app_wa_template', array( __CLASS__, 'wa_template' ) );
		add_action( 'admin_post_dokan_app_clear_search_log', array( __CLASS__, 'clear_search_log' ) );
		add_action( 'admin_post_dokan_app_rebuild_search', array( __CLASS__, 'rebuild_search' ) );
		add_action( 'admin_post_dokan_app_test_claude', array( __CLASS__, 'test_claude' ) );

		// Orders list badge — legacy (posts) screen.
		add_filter( 'manage_edit-shop_order_columns', array( __CLASS__, 'add_column' ), 20 );
		add_action( 'manage_shop_order_posts_custom_column', array( __CLASS__, 'render_column_legacy' ), 10, 2 );
		// HPOS screen.
		add_filter( 'manage_woocommerce_page_wc-orders_columns', array( __CLASS__, 'add_column' ), 20 );
		add_action( 'manage_woocommerce_page_wc-orders_custom_column', array( __CLASS__, 'render_column_hpos' ), 10, 2 );
		add_action( 'admin_head', array( __CLASS__, 'column_css' ) );

		add_filter( 'plugin_action_links_' . plugin_basename( DOKAN_APP_FILE ), array( __CLASS__, 'action_links' ) );
	}

	/**
	 * Plugin row link.
	 *
	 * @param array $links Links.
	 * @return array
	 */
	public static function action_links( $links ) {
		array_unshift( $links, '<a href="' . esc_url( admin_url( 'admin.php?page=' . self::SLUG ) ) . '">الإعدادات</a>' );
		return $links;
	}

	/**
	 * Menu.
	 */
	public static function menu() {
		add_submenu_page(
			'woocommerce',
			'تطبيق ' . Dokan_App_Helpers::store_short(),
			'تطبيق ' . Dokan_App_Helpers::store_short(),
			'manage_woocommerce',
			self::SLUG,
			array( __CLASS__, 'render_page' )
		);
	}

	/* ------------------------------------------------------------------
	 * Orders column
	 * ------------------------------------------------------------------ */

	/**
	 * Add column after order number.
	 *
	 * @param array $columns Columns.
	 * @return array
	 */
	public static function add_column( $columns ) {
		$new = array();
		foreach ( $columns as $k => $v ) {
			$new[ $k ] = $v;
			if ( 'order_number' === $k ) {
				$new['dokan_app'] = 'تطبيق';
			}
		}
		if ( ! isset( $new['dokan_app'] ) ) {
			$new['dokan_app'] = 'تطبيق';
		}
		return $new;
	}

	/**
	 * Legacy column.
	 *
	 * @param string $column  Column.
	 * @param int    $post_id Post id.
	 */
	public static function render_column_legacy( $column, $post_id ) {
		if ( 'dokan_app' !== $column ) {
			return;
		}
		$order = wc_get_order( $post_id );
		self::badge( $order );
	}

	/**
	 * HPOS column.
	 *
	 * @param string   $column Column.
	 * @param WC_Order $order  Order.
	 */
	public static function render_column_hpos( $column, $order ) {
		if ( 'dokan_app' !== $column ) {
			return;
		}
		if ( ! $order instanceof WC_Order ) {
			$order = wc_get_order( $order );
		}
		self::badge( $order );
	}

	/**
	 * Print badge.
	 *
	 * @param WC_Order|false $order Order.
	 */
	private static function badge( $order ) {
		if ( ! $order instanceof WC_Order || ! $order->get_meta( '_dokan_app_order' ) ) {
			echo '<span aria-hidden="true">–</span>';
			return;
		}
		$p     = (string) $order->get_meta( '_dokan_app_platform' );
		$title = 'ios' === $p ? 'iOS' : ( 'android' === $p ? 'Android' : '' );
		echo '<span class="dokan-app-badge" title="' . esc_attr( $title ) . '">تطبيق' . ( $title ? ' · ' . esc_html( $title ) : '' ) . '</span>';
	}

	/**
	 * Column CSS.
	 */
	public static function column_css() {
		$screen = function_exists( 'get_current_screen' ) ? get_current_screen() : null;
		if ( ! $screen || ! in_array( $screen->id, array( 'edit-shop_order', 'woocommerce_page_wc-orders' ), true ) ) {
			return;
		}
		echo '<style>.column-dokan_app{width:84px}.dokan-app-badge{display:inline-block;padding:2px 8px;border-radius:10px;background:#e8f5e9;color:#1b5e20;font-size:11px;font-weight:600;white-space:nowrap}</style>';
	}

	/* ------------------------------------------------------------------
	 * Settings page
	 * ------------------------------------------------------------------ */

	/**
	 * Render page.
	 */
	public static function render_page() {
		if ( ! current_user_can( 'manage_woocommerce' ) ) {
			wp_die( esc_html__( 'ليس لديك صلاحية.', 'dokan-app' ) );
		}
		$s       = wp_parse_args( (array) get_option( Dokan_App_Helpers::OPT_SETTINGS, array() ), Dokan_App_Helpers::defaults() );
		$sa_raw  = (string) get_option( Dokan_App_Helpers::OPT_FCM_SA, '' );
		$sa      = Dokan_App_Push::service_account();
		$banners = is_array( $s['banners'] ) ? $s['banners'] : array();
		$banners[] = array(
			'image' => '',
			'title' => '',
			'link'  => '',
		); // One empty row for adding.
		$notice = isset( $_GET['dokan_app_msg'] ) ? sanitize_key( wp_unslash( $_GET['dokan_app_msg'] ) ) : ''; // phpcs:ignore WordPress.Security.NonceVerification
		$count  = isset( $_GET['n'] ) ? absint( $_GET['n'] ) : 0; // phpcs:ignore WordPress.Security.NonceVerification
		$msgs   = array(
			'saved'      => array( 'success', 'تم حفظ الإعدادات.' ),
			'sa_invalid' => array( 'error', 'ملف حساب الخدمة (Service Account JSON) غير صالح. لم يتم حفظه.' ),
			'sent'       => array( 'success', 'تم إرسال الإشعار لكل أجهزة التطبيق، المسجّلين وغير المسجّلين.' ),
			'sent_fail'  => array( 'error', sprintf( 'ما قدرنا نرسل الإشعار العام (وصل لـ %d جهاز فقط من النسخ القديمة). تأكد من ملف Firebase.', $count ) ),
			'push_off'   => array( 'error', 'الإشعارات غير مفعّلة: أضف ملف حساب الخدمة لـ Firebase أولاً.' ),
			'empty'      => array( 'error', 'يرجى كتابة عنوان ونص الإشعار.' ),
			'no_device'  => array( 'error', 'الرقم موجود، بس ما فيه جوال مربوط بالإشعارات: سجّل دخول في التطبيق بهالرقم وشغّل الإشعارات للتطبيق، وبعدها افتح التطبيق مرة.' ),
			'test_sent'  => array( 'success', sprintf( 'تم إرسال إشعار تجريبي إلى %d جهاز.', $count ) ),
			'no_user'    => array( 'error', 'لم يتم العثور على عميل بهذا الرقم أو لا توجد لديه أجهزة مسجلة.' ),
			'log_clear'  => array( 'success', 'تم مسح سجل البحث.' ),
			'reindexed'  => array( 'success', 'تمت إعادة بناء فهرس البحث.' ),
			'claude_ok'  => array( 'success', 'تم الاتصال بـ Claude بنجاح.' ),
			'claude_bad' => array( 'error', 0 === $count ? 'تعذر الاتصال بـ Claude (قد يكون الخادم يمنع الاتصالات الخارجية، مثل نسخة الـ staging).' : sprintf( 'رفض Claude الطلب (HTTP %d). تأكد من المفتاح واسم النموذج.', $count ) ),
			'claude_nok' => array( 'error', 'أدخل مفتاح Claude API أولاً.' ),
		);
		$tab = isset( $_GET['tab'] ) && in_array( $_GET['tab'], array( 'search', 'errors' ), true ) ? sanitize_key( $_GET['tab'] ) : 'settings'; // phpcs:ignore WordPress.Security.NonceVerification
		?>
		<div class="wrap" dir="rtl" style="max-width:960px">
			<h1>تطبيق <?php echo esc_html( Dokan_App_Helpers::store_short() ); ?></h1>
			<?php if ( isset( $msgs[ $notice ] ) ) : ?>
				<div class="notice notice-<?php echo esc_attr( $msgs[ $notice ][0] ); ?> is-dismissible"><p><?php echo esc_html( $msgs[ $notice ][1] ); ?></p></div>
			<?php endif; ?>
			<nav class="nav-tab-wrapper" style="margin-bottom:12px">
				<a class="nav-tab <?php echo 'settings' === $tab ? 'nav-tab-active' : ''; ?>" href="<?php echo esc_url( admin_url( 'admin.php?page=' . self::SLUG ) ); ?>">الإعدادات</a>
				<a class="nav-tab <?php echo 'search' === $tab ? 'nav-tab-active' : ''; ?>" href="<?php echo esc_url( admin_url( 'admin.php?page=' . self::SLUG . '&tab=search' ) ); ?>">بحث العملاء</a>
				<a class="nav-tab <?php echo 'errors' === $tab ? 'nav-tab-active' : ''; ?>" href="<?php echo esc_url( admin_url( 'admin.php?page=' . self::SLUG . '&tab=errors' ) ); ?>">أخطاء التطبيق</a>
			</nav>
			<?php
			if ( 'errors' === $tab ) {
				Dokan_App_Reliability::render_admin_tab();
				echo '</div>';
				return;
			}
			if ( 'search' === $tab ) {
				self::render_search_tab();
				echo '</div>';
				return;
			}
			?>

			<div class="notice notice-info inline" style="padding:8px 12px">
				<strong>حساب مراجعة أبل وجوجل:</strong>
				الجوال <code id="dokan-review-phone">0500000001</code>
				الرمز <code id="dokan-review-code"><?php echo esc_html( Dokan_App_OTP::review_code() ); ?></code>
				— لا تُرسل له رسائل، ويُستخدم فقط لمراجعي المتاجر.
			</div>
			<p>رابط واجهة التطبيق: <code><?php echo esc_html( rest_url( DOKAN_APP_NS ) ); ?></code></p>

			<form method="post" action="<?php echo esc_url( admin_url( 'admin-post.php' ) ); ?>">
				<input type="hidden" name="action" value="dokan_app_save_settings">
				<?php wp_nonce_field( 'dokan_app_save_settings' ); ?>

				<h2>إرسال رمز التحقق (OTP)</h2>
				<table class="form-table" role="presentation">
					<tr>
						<th scope="row">طريقة الإرسال</th>
						<td>
							<select name="s[otp_sender]">
								<option value="none" <?php selected( $s['otp_sender'], 'none' ); ?>>غير مفعّل (أو عبر إضافة أخرى بفلتر dokan_app_send_otp)</option>
								<option value="whatsapp" <?php selected( $s['otp_sender'], 'whatsapp' ); ?>>واتساب (WhatsApp Cloud API)</option>
								<option value="sms" <?php selected( $s['otp_sender'], 'sms' ); ?>>بوابة SMS عامة (HTTP)</option>
							</select>
						</td>
					</tr>
					<tr><th colspan="2"><strong>واتساب</strong></th></tr>
					<tr>
						<th scope="row"><label for="wa_pnid">Phone Number ID</label></th>
						<td><input id="wa_pnid" class="regular-text" dir="ltr" name="s[wa_phone_number_id]" value="<?php echo esc_attr( $s['wa_phone_number_id'] ); ?>"></td>
					</tr>
					<tr>
						<th scope="row"><label for="wa_tok">Access Token</label></th>
						<td><input id="wa_tok" type="password" autocomplete="new-password" class="regular-text" dir="ltr" name="s[wa_access_token]" value="" placeholder="<?php echo $s['wa_access_token'] ? esc_attr( '•••••••• (محفوظ — اتركه فارغًا للإبقاء)' ) : ''; ?>"></td>
					</tr>
					<tr>
						<th scope="row"><label for="wa_tpl">اسم القالب (Authentication)</label></th>
						<td><input id="wa_tpl" class="regular-text" dir="ltr" name="s[wa_template_name]" value="<?php echo esc_attr( $s['wa_template_name'] ); ?>">
						<p class="description">قالب من فئة Authentication يحتوي على متغير الرمز وزر نسخ الرمز.</p>
						<?php if ( class_exists( 'Tanin_WA_Bot' ) ) : ?>
							<p><a class="button" href="<?php echo esc_url( wp_nonce_url( admin_url( 'admin-post.php?action=dokan_app_wa_template' ), 'dokan_app_wa_template' ) ); ?>">إنشاء قالب رمز الدخول على رقم واتساب المتجر</a>
							<?php $st = get_option( 'dokan_app_wa_tpl_status' ); if ( $st ) : ?><span class="description"> الحالة: <code dir="ltr"><?php echo esc_html( $st ); ?></code></span><?php endif; ?></p>
						<?php endif; ?></td>
					</tr>
					<tr>
						<th scope="row"><label for="wa_lang">رمز اللغة</label></th>
						<td><input id="wa_lang" class="small-text" dir="ltr" name="s[wa_language]" value="<?php echo esc_attr( $s['wa_language'] ); ?>"></td>
					</tr>
					<tr>
						<th scope="row"><label for="wa_lang_en">رمز لغة القالب الإنجليزي (اختياري)</label></th>
						<td><input id="wa_lang_en" class="small-text" dir="ltr" name="s[wa_language_en]" value="<?php echo esc_attr( $s['wa_language_en'] ); ?>" placeholder="en">
						<p class="description">إذا اعتمدت نسخة إنجليزية من نفس القالب، اكتب رمزها (مثل en أو en_US) لترسل للعملاء الذين يستخدمون التطبيق بالإنجليزي.</p></td>
					</tr>
					<tr><th colspan="2"><strong>بوابة SMS</strong></th></tr>
					<tr>
						<th scope="row"><label for="sms_url">رابط البوابة</label></th>
						<td><input id="sms_url" class="large-text" dir="ltr" name="s[sms_url]" value="<?php echo esc_attr( $s['sms_url'] ); ?>">
						<p class="description">استخدم <code>{phone}</code> و <code>{message}</code> داخل الرابط، مثال: <code dir="ltr">https://gateway.example/send?user=X&amp;pass=Y&amp;to={phone}&amp;msg={message}</code>. في وضع POST تُرسل متغيرات الرابط كحقول نموذج.</p></td>
					</tr>
					<tr>
						<th scope="row">الطريقة</th>
						<td><select name="s[sms_method]">
							<option value="GET" <?php selected( $s['sms_method'], 'GET' ); ?>>GET</option>
							<option value="POST" <?php selected( $s['sms_method'], 'POST' ); ?>>POST</option>
						</select></td>
					</tr>
					<tr>
						<th scope="row"><label for="sms_msg">نص الرسالة</label></th>
						<td><input id="sms_msg" class="large-text" name="s[sms_message]" value="<?php echo esc_attr( $s['sms_message'] ); ?>">
						<p class="description">يجب أن يحتوي على <code>{code}</code>.</p></td>
					</tr>
					<tr>
						<th scope="row"><label for="sms_msg_en">نص الرسالة (إنجليزي)</label></th>
						<td><input id="sms_msg_en" class="large-text" dir="ltr" name="s[sms_message_en]" value="<?php echo esc_attr( $s['sms_message_en'] ); ?>"></td>
					</tr>
					<tr>
						<th scope="row">القنوات المتاحة في التطبيق</th>
						<td><code dir="ltr"><?php echo esc_html( implode( ', ', Dokan_App_OTP::channels() ) ); ?></code>
						<p class="description">يظهر للعميل اختيار واتساب أو SMS حسب المضبوط هنا. "طريقة الإرسال" أعلاه هي القناة المفضلة، وإذا فشلت يُرسل بالقناة الثانية تلقائيًا.</p></td>
					</tr>
				</table>

				<h2>الإشعارات (Firebase Cloud Messaging)</h2>
				<table class="form-table" role="presentation">
					<tr>
						<th scope="row"><label for="fcm_sa">Service Account JSON</label></th>
						<td>
							<?php if ( $sa ) : ?>
								<p>✅ محفوظ للمشروع: <code dir="ltr"><?php echo esc_html( $sa['project_id'] ); ?></code></p>
							<?php elseif ( '' !== $sa_raw ) : ?>
								<p>⚠️ المحفوظ غير صالح.</p>
							<?php endif; ?>
							<textarea id="fcm_sa" name="fcm_sa" rows="5" class="large-text code" dir="ltr" placeholder="<?php echo $sa ? esc_attr( 'اتركه فارغًا للإبقاء على الملف الحالي' ) : '{ &quot;type&quot;: &quot;service_account&quot;, ... }'; ?>"></textarea>
							<label><input type="checkbox" name="fcm_sa_clear" value="1"> حذف الملف المحفوظ</label>
							<?php if ( ! function_exists( 'openssl_sign' ) ) : ?>
								<p style="color:#b32d2e">امتداد OpenSSL غير متوفر على الخادم، الإشعارات لن تعمل.</p>
							<?php endif; ?>
						</td>
					</tr>
				</table>

				<h2>الدعم والتواصل</h2>
				<table class="form-table" role="presentation">
					<tr>
						<th scope="row"><label for="cw_url">Chatwoot Base URL</label></th>
						<td><input id="cw_url" class="regular-text" dir="ltr" name="s[chatwoot_base_url]" value="<?php echo esc_attr( $s['chatwoot_base_url'] ); ?>" placeholder="https://support.dokansa.com"></td>
					</tr>
					<tr>
						<th scope="row"><label for="cw_tok">Chatwoot Website Token</label></th>
						<td><input id="cw_tok" class="regular-text" dir="ltr" name="s[chatwoot_token]" value="<?php echo esc_attr( $s['chatwoot_token'] ); ?>"></td>
					</tr>
					<tr>
						<th scope="row"><label for="wa_num">رقم واتساب</label></th>
						<td><input id="wa_num" class="regular-text" dir="ltr" name="s[whatsapp]" value="<?php echo esc_attr( $s['whatsapp'] ); ?>" placeholder="9665XXXXXXXX"></td>
					</tr>
				</table>

				<h2>التوصيل</h2>
				<table class="form-table" role="presentation">
					<tr>
						<th scope="row"><label for="cutoff">آخر موعد للطلب (الرياض)</label></th>
						<td><input id="cutoff" type="time" name="s[riyadh_cutoff]" value="<?php echo esc_attr( $s['riyadh_cutoff'] ); ?>"></td>
					</tr>
					<tr>
						<th scope="row"><label for="fsm">الشحن المجاني من (ريال)</label></th>
						<td><input id="fsm" type="number" min="0" step="1" class="small-text" name="s[free_shipping_min]" value="<?php echo esc_attr( isset( $s['free_shipping_min'] ) ? $s['free_shipping_min'] : '' ); ?>">
						<p class="description">يظهر في سلة التطبيق كشريط «باقي كذا ريال للشحن المجاني». اتركه فاضي ليُقرأ من إعدادات الشحن في ووكومرس.</p></td>
					</tr>
					<tr>
						<th scope="row"><label for="dn_r">ملاحظة التوصيل — الرياض</label></th>
						<td><textarea id="dn_r" class="large-text" rows="2" name="s[delivery_note_riyadh]"><?php echo esc_textarea( $s['delivery_note_riyadh'] ); ?></textarea></td>
					</tr>
					<tr>
						<th scope="row"><label for="dn_k">ملاحظة التوصيل — باقي المملكة</label></th>
						<td><textarea id="dn_k" class="large-text" rows="2" name="s[delivery_note_ksa]"><?php echo esc_textarea( $s['delivery_note_ksa'] ); ?></textarea></td>
					</tr>
					<tr>
						<th scope="row"><label for="dn_x">ملاحظة إضافية</label></th>
						<td><textarea id="dn_x" class="large-text" rows="2" name="s[delivery_note_extra]"><?php echo esc_textarea( $s['delivery_note_extra'] ); ?></textarea>
						<p class="description">تظهر في مربع الشحن في سلة التطبيق ويستخدمها المساعد الذكي (مثل: استلام مجاني من المحل).</p></td>
					</tr>
					<tr><th colspan="2"><strong>English</strong></th></tr>
					<tr>
						<th scope="row"><label for="dn_r_en">Delivery note — Riyadh</label></th>
						<td><textarea id="dn_r_en" class="large-text" rows="2" dir="ltr" name="s[delivery_note_riyadh_en]"><?php echo esc_textarea( $s['delivery_note_riyadh_en'] ); ?></textarea></td>
					</tr>
					<tr>
						<th scope="row"><label for="dn_k_en">Delivery note — rest of KSA</label></th>
						<td><textarea id="dn_k_en" class="large-text" rows="2" dir="ltr" name="s[delivery_note_ksa_en]"><?php echo esc_textarea( $s['delivery_note_ksa_en'] ); ?></textarea></td>
					</tr>
					<tr>
						<th scope="row"><label for="dn_x_en">Extra note</label></th>
						<td><textarea id="dn_x_en" class="large-text" rows="2" dir="ltr" name="s[delivery_note_extra_en]"><?php echo esc_textarea( $s['delivery_note_extra_en'] ); ?></textarea></td>
					</tr>
				</table>

				<h2>البحث الذكي والمساعد (Claude)</h2>
				<table class="form-table" role="presentation">
					<tr>
						<th scope="row"><label for="claude_key">Claude API key</label></th>
						<td>
							<input id="claude_key" type="password" autocomplete="new-password" class="regular-text" dir="ltr" name="claude_key" value="" placeholder="<?php echo '' !== Dokan_App_Claude::key_hint() ? esc_attr( 'محفوظ: ' . Dokan_App_Claude::key_hint() . ' — اتركه فارغًا للإبقاء' ) : 'sk-ant-...'; ?>">
							<label><input type="checkbox" name="claude_key_clear" value="1"> حذف المفتاح المحفوظ</label>
							<p class="description">يُحفظ على الخادم فقط ولا يُرسل للتطبيق. بدون مفتاح يعمل البحث والمساعد بالقواعد الداخلية.</p>
						</td>
					</tr>
					<tr>
						<th scope="row"><label for="claude_model">Claude model</label></th>
						<td><input id="claude_model" class="regular-text" dir="ltr" name="s[claude_model]" value="<?php echo esc_attr( $s['claude_model'] ); ?>"></td>
					</tr>
					<tr>
						<th scope="row">تفعيل المساعد الذكي</th>
						<td><label><input type="checkbox" name="s[assistant_enabled]" value="1" <?php checked( ! empty( $s['assistant_enabled'] ) ); ?>> تفعيل (يتطلب مفتاح Claude)</label></td>
					</tr>
					<tr>
						<th scope="row"><label for="pop_s">عمليات البحث الشائعة</label></th>
						<td><textarea id="pop_s" class="large-text" rows="4" name="s[popular_searches]"><?php echo esc_textarea( $s['popular_searches'] ); ?></textarea>
						<p class="description">كلمة في كل سطر، تظهر في شاشة البحث. اتركها فارغة لعرض أكثر ما يبحث عنه العملاء تلقائيًا.</p></td>
					</tr>
					<tr>
						<th scope="row"><label for="pop_s_en">Popular searches (English)</label></th>
						<td><textarea id="pop_s_en" class="large-text" rows="4" dir="ltr" name="s[popular_searches_en]"><?php echo esc_textarea( $s['popular_searches_en'] ); ?></textarea></td>
					</tr>
				</table>

				<h2>السياسات</h2>
				<p class="description">اختر صفحة لكل سياسة (تلقائي = يبحث عن الصفحة بالرابط المعتاد). تُعرض الترجمة الإنجليزية من Polylang إن وجدت.</p>
				<table class="form-table" role="presentation">
					<?php foreach ( Dokan_App_REST::policy_defs() as $pkey => $pdef ) : ?>
						<?php $auto = Dokan_App_REST::policy_page( $pkey ); ?>
						<tr>
							<th scope="row"><label for="pol_<?php echo esc_attr( $pkey ); ?>"><?php echo esc_html( $pdef['title'][0] ); ?></label></th>
							<td>
								<?php
								wp_dropdown_pages(
									array(
										'name'              => 's[policy_' . esc_attr( $pkey ) . ']',
										'id'                => 'pol_' . esc_attr( $pkey ),
										'selected'          => (int) $s[ 'policy_' . $pkey ],
										'show_option_none'  => 'تلقائي',
										'option_none_value' => '0',
										'post_status'       => 'publish',
									)
								);
								?>
								<label><input type="checkbox" name="policy_off[<?php echo esc_attr( $pkey ); ?>]" value="1" <?php checked( (int) $s[ 'policy_' . $pkey ] < 0 ); ?>> إخفاء</label>
								<p class="description">الحالية: <?php echo $auto ? esc_html( get_the_title( $auto ) . ' (#' . $auto . ')' ) : 'لا توجد'; ?></p>
							</td>
						</tr>
					<?php endforeach; ?>
					<tr>
						<th scope="row"><label for="cmp_ar">الشكاوى والإلغاء</label></th>
						<td><textarea id="cmp_ar" class="large-text" rows="4" name="s[complaints_ar]"><?php echo esc_textarea( $s['complaints_ar'] ); ?></textarea></td>
					</tr>
					<tr>
						<th scope="row"><label for="cmp_en">Complaints & cancellation (English)</label></th>
						<td><textarea id="cmp_en" class="large-text" rows="4" dir="ltr" name="s[complaints_en]"><?php echo esc_textarea( $s['complaints_en'] ); ?></textarea></td>
					</tr>
				</table>

				<h2>البنرات</h2>
				<p class="description">اترك رابط الصورة فارغًا لحذف الصف. الرابط يمكن أن يكون رابط منتج/تصنيف من الموقع.</p>
				<table class="widefat striped" id="dokan-app-banners" style="max-width:900px">
					<thead><tr><th>رابط الصورة</th><th>العنوان</th><th>الرابط</th></tr></thead>
					<tbody>
					<?php foreach ( $banners as $i => $b ) : ?>
						<tr>
							<td><input class="large-text" dir="ltr" name="banners[<?php echo (int) $i; ?>][image]" value="<?php echo esc_attr( isset( $b['image'] ) ? $b['image'] : '' ); ?>"></td>
							<td><input class="large-text" name="banners[<?php echo (int) $i; ?>][title]" value="<?php echo esc_attr( isset( $b['title'] ) ? $b['title'] : '' ); ?>"></td>
							<td><input class="large-text" dir="ltr" name="banners[<?php echo (int) $i; ?>][link]" value="<?php echo esc_attr( isset( $b['link'] ) ? $b['link'] : '' ); ?>"></td>
						</tr>
					<?php endforeach; ?>
					</tbody>
				</table>
				<p><button type="button" class="button" id="dokan-app-add-banner">+ إضافة صف</button></p>

				<h2>أقل إصدار مسموح للتطبيق</h2>
				<table class="form-table" role="presentation">
					<tr>
						<th scope="row"><label for="min_ios">iOS</label></th>
						<td><input id="min_ios" class="small-text" dir="ltr" name="s[min_ios]" value="<?php echo esc_attr( $s['min_ios'] ); ?>"></td>
					</tr>
					<tr>
						<th scope="row"><label for="min_and">Android</label></th>
						<td><input id="min_and" class="small-text" dir="ltr" name="s[min_android]" value="<?php echo esc_attr( $s['min_android'] ); ?>"></td>
					</tr>
					<tr>
						<th scope="row">نقل مستخدمي أندرويد</th>
						<td><label><input type="checkbox" name="s[android_move]" value="1" <?php checked( ! empty( $s['android_move'] ) ); ?>>
							اطلب من مستخدمي تطبيق أندرويد القديم تنزيل التطبيق الجديد (sa.dokansa.shop)</label>
							<p class="description">فعّلها فقط بعد ما التطبيق الجديد ينزل على Google Play.</p></td>
					</tr>
					<tr>
						<th scope="row">الدفع المدمج (ماي فاتورة)</th>
						<td><label><input type="checkbox" name="s[embedded_pay]" value="1" <?php checked( ! empty( $s['embedded_pay'] ) ); ?>>
							صفحة دفع بتصميم المتجر داخل التطبيق: Apple Pay وSTC Pay ومدى وفيزا، على نفس حساب ماي فاتورة</label>
							<p class="description">حالة الربط مع ماي فاتورة: <code dir="ltr"><?php echo esc_html( class_exists( 'Dokan_App_Embedded_Pay' ) ? Dokan_App_Embedded_Pay::health() : 'n/a' ); ?></code>
							— لو ما اشتغلت الجلسة، يتحول العميل تلقائياً لصفحة الدفع العادية.</p></td>
					</tr>
				</table>

				<?php submit_button( 'حفظ الإعدادات' ); ?>
			</form>

			<form method="post" action="<?php echo esc_url( admin_url( 'admin-post.php' ) ); ?>">
				<input type="hidden" name="action" value="dokan_app_test_claude">
				<?php wp_nonce_field( 'dokan_app_test_claude' ); ?>
				<?php submit_button( 'اختبار الاتصال بـ Claude', 'secondary', 'submit', false ); ?>
			</form>

			<hr>
			<?php Dokan_App_ApplePay::render_form(); ?>
			<hr>
			<h2>إرسال إشعار لجميع مستخدمي التطبيق</h2>
			<p class="description">يوصل لكل من عنده التطبيق ومفعّل الإشعارات، سواء سجّل دخول أو لا.</p>
			<form method="post" action="<?php echo esc_url( admin_url( 'admin-post.php' ) ); ?>" onsubmit="return confirm('سيتم إرسال الإشعار لجميع المستخدمين. متابعة؟');">
				<input type="hidden" name="action" value="dokan_app_broadcast">
				<?php wp_nonce_field( 'dokan_app_broadcast' ); ?>
				<table class="form-table" role="presentation">
					<?php if ( Dokan_App_Helpers::is_dokan() ) : ?>
					<tr>
						<th scope="row"><label for="b_app">التطبيق</label></th>
						<td><select id="b_app" name="app">
							<option value="dokan">دكان</option>
							<option value="tanin">التنين</option>
							<option value="pets">بيتس</option>
							<option value="all">التطبيقات الثلاثة</option>
						</select>
						<p class="description">كل تطبيق يوصله إشعاره فقط. رقم المنتج (لو كتبته) لازم يكون من نفس المتجر؛ مع «الثلاثة» يُرسل رابط المنتج لتطبيق دكان فقط.</p></td>
					</tr>
					<?php endif; ?>
					<tr>
						<th scope="row"><label for="b_title">العنوان</label></th>
						<td><input id="b_title" class="regular-text" name="title" maxlength="80" required></td>
					</tr>
					<tr>
						<th scope="row"><label for="b_body">النص</label></th>
						<td><textarea id="b_body" class="large-text" rows="3" name="body" maxlength="240" required></textarea></td>
					</tr>
					<tr>
						<th scope="row"><label for="b_title_en">Title (English, optional)</label></th>
						<td><input id="b_title_en" class="regular-text" dir="ltr" name="title_en" maxlength="80"></td>
					</tr>
					<tr>
						<th scope="row"><label for="b_body_en">Text (English, optional)</label></th>
						<td><textarea id="b_body_en" class="large-text" rows="3" dir="ltr" name="body_en" maxlength="240"></textarea>
						<p class="description">إذا كتبتها، يصل النص الإنجليزي للعملاء الذين يستخدمون التطبيق بالإنجليزي.</p></td>
					</tr>
					<tr>
						<th scope="row"><label for="b_pid">رقم المنتج (اختياري)</label></th>
						<td><input id="b_pid" type="number" min="0" class="small-text" name="product_id">
						<p class="description">عند الضغط على الإشعار يفتح التطبيق صفحة هذا المنتج.</p></td>
					</tr>
				</table>
				<?php submit_button( 'إرسال الإشعار', 'primary', 'submit', true, Dokan_App_Push::is_configured() ? array() : array( 'disabled' => 'disabled' ) ); ?>
			</form>

			<?php
			global $wpdb;
			$dk_users = (int) $wpdb->get_var( $wpdb->prepare( "SELECT COUNT(DISTINCT user_id) FROM {$wpdb->usermeta} WHERE meta_key = %s", Dokan_App_Push::META_DEVICES ) ); // phpcs:ignore WordPress.DB
			$dk_new   = (int) $wpdb->get_var( $wpdb->prepare( "SELECT COUNT(*) FROM {$wpdb->usermeta} WHERE meta_key = %s AND meta_value LIKE %s", Dokan_App_Push::META_DEVICES, '%"topics";b:1%' ) ); // phpcs:ignore WordPress.DB
			?>
			<p class="description">عملاء مسجّلين دخول وجوالاتهم مربوطة بالإشعارات: <strong><?php echo (int) $dk_users; ?></strong> (منهم <?php echo (int) $dk_new; ?> على آخر تحديث). غير المسجّلين ما ينحسبون هنا لكن يوصلهم الإشعار العام.</p>
			<h3>إشعار تجريبي لعميل</h3>
			<form method="post" action="<?php echo esc_url( admin_url( 'admin-post.php' ) ); ?>">
				<input type="hidden" name="action" value="dokan_app_test_push">
				<?php wp_nonce_field( 'dokan_app_test_push' ); ?>
				<input name="phone" class="regular-text" dir="ltr" placeholder="05XXXXXXXX" required>
				<?php submit_button( 'إرسال تجريبي', 'secondary', 'submit', false ); ?>
			</form>
		</div>
		<script>
		(function(){
			var btn = document.getElementById('dokan-app-add-banner');
			if (!btn) { return; }
			btn.addEventListener('click', function(){
				var tbody = document.querySelector('#dokan-app-banners tbody');
				var i = tbody.rows.length + Date.now() % 1000;
				var tr = document.createElement('tr');
				tr.innerHTML = '<td><input class="large-text" dir="ltr" name="banners['+i+'][image]"></td>' +
					'<td><input class="large-text" name="banners['+i+'][title]"></td>' +
					'<td><input class="large-text" dir="ltr" name="banners['+i+'][link]"></td>';
				tbody.appendChild(tr);
			});
		})();
		</script>
		<?php
	}

	/**
	 * Redirect back with message.
	 *
	 * @param string $msg Msg key.
	 * @param int    $n   Count.
	 */
	private static function back( $msg, $n = 0, $tab = '' ) {
		$args = array(
			'page'          => self::SLUG,
			'dokan_app_msg' => $msg,
		);
		if ( '' !== $tab ) {
			$args['tab'] = $tab;
		}
		if ( $n ) {
			$args['n'] = $n;
		}
		wp_safe_redirect( add_query_arg( $args, admin_url( 'admin.php' ) ) );
		exit;
	}

	/**
	 * Save settings.
	 */
	public static function save_settings() {
		if ( ! current_user_can( 'manage_woocommerce' ) ) {
			wp_die( esc_html__( 'ليس لديك صلاحية.', 'dokan-app' ), '', array( 'response' => 403 ) );
		}
		check_admin_referer( 'dokan_app_save_settings' );

		$old = wp_parse_args( (array) get_option( Dokan_App_Helpers::OPT_SETTINGS, array() ), Dokan_App_Helpers::defaults() );
		$in  = isset( $_POST['s'] ) && is_array( $_POST['s'] ) ? wp_unslash( $_POST['s'] ) : array(); // phpcs:ignore WordPress.Security.ValidatedSanitizedInput
		$get = function ( $k ) use ( $in ) {
			return isset( $in[ $k ] ) && is_scalar( $in[ $k ] ) ? (string) $in[ $k ] : '';
		};

		$new                       = $old;
		$sender                    = $get( 'otp_sender' );
		$new['otp_sender']         = in_array( $sender, array( 'none', 'whatsapp', 'sms' ), true ) ? $sender : 'none';
		$new['wa_phone_number_id'] = preg_replace( '/\D+/', '', $get( 'wa_phone_number_id' ) );
		$tok                       = trim( sanitize_text_field( $get( 'wa_access_token' ) ) );
		if ( '' !== $tok ) {
			$new['wa_access_token'] = $tok;
		}
		$new['wa_template_name']     = sanitize_key( $get( 'wa_template_name' ) );
		$lang                        = preg_replace( '/[^A-Za-z_]/', '', $get( 'wa_language' ) );
		$new['wa_language']          = '' !== $lang ? $lang : 'ar';
		$new['sms_url']              = esc_url_raw( trim( $get( 'sms_url' ) ), array( 'https', 'http' ) );
		$new['sms_method']           = 'POST' === strtoupper( $get( 'sms_method' ) ) ? 'POST' : 'GET';
		$new['sms_message']          = sanitize_text_field( $get( 'sms_message' ) );
		$new['chatwoot_base_url']    = esc_url_raw( trim( $get( 'chatwoot_base_url' ) ), array( 'https', 'http' ) );
		$new['chatwoot_token']       = preg_replace( '/[^A-Za-z0-9_\-]/', '', $get( 'chatwoot_token' ) );
		$new['whatsapp']             = preg_replace( '/[^\d+]/', '', $get( 'whatsapp' ) );
		$cut                         = $get( 'riyadh_cutoff' );
		$new['riyadh_cutoff']        = preg_match( '/^([01]\d|2[0-3]):[0-5]\d$/', $cut ) ? $cut : '15:00';
		$new['delivery_note_riyadh'] = sanitize_textarea_field( $get( 'delivery_note_riyadh' ) );
		$new['delivery_note_ksa']    = sanitize_textarea_field( $get( 'delivery_note_ksa' ) );
		$fsm                         = (int) $get( 'free_shipping_min' );
		$new['free_shipping_min']    = $fsm > 0 && $fsm < 100000 ? (string) $fsm : '';
		foreach ( array( 'delivery_note_extra', 'delivery_note_riyadh_en', 'delivery_note_ksa_en', 'delivery_note_extra_en', 'popular_searches', 'popular_searches_en', 'complaints_ar', 'complaints_en' ) as $tk ) {
			$new[ $tk ] = sanitize_textarea_field( $get( $tk ) );
		}
		$new['sms_message_en']    = sanitize_text_field( $get( 'sms_message_en' ) );
		$new['wa_language_en']    = preg_replace( '/[^A-Za-z_]/', '', $get( 'wa_language_en' ) );
		$model                    = preg_replace( '/[^A-Za-z0-9.\-_]/', '', $get( 'claude_model' ) );
		$new['claude_model']      = '' !== $model ? $model : Dokan_App_Claude::DEFAULT_MODEL;
		$new['assistant_enabled'] = '1' === $get( 'assistant_enabled' );
		$off                      = isset( $_POST['policy_off'] ) && is_array( $_POST['policy_off'] ) ? array_map( 'sanitize_key', array_keys( wp_unslash( $_POST['policy_off'] ) ) ) : array(); // phpcs:ignore WordPress.Security.ValidatedSanitizedInput
		foreach ( array_keys( Dokan_App_REST::policy_defs() ) as $pk ) {
			$new[ 'policy_' . $pk ] = in_array( $pk, $off, true ) ? -1 : absint( $get( 'policy_' . $pk ) );
		}
		if ( ! empty( $_POST['claude_key_clear'] ) ) {
			Dokan_App_Claude::save_key( '' );
		} else {
			$ck = isset( $_POST['claude_key'] ) ? preg_replace( '/[^A-Za-z0-9_\-]/', '', (string) wp_unslash( $_POST['claude_key'] ) ) : ''; // phpcs:ignore WordPress.Security.ValidatedSanitizedInput
			if ( strlen( $ck ) >= 20 ) {
				Dokan_App_Claude::save_key( $ck );
			}
		}
		$ver                         = function ( $v ) {
			return preg_match( '/^\d+(\.\d+){0,3}$/', $v ) ? $v : '1.0.0';
		};
		$new['min_ios']              = $ver( trim( $get( 'min_ios' ) ) );
		$new['min_android']          = $ver( trim( $get( 'min_android' ) ) );
		$new['android_move']         = '1' === $get( 'android_move' );
		$new['embedded_pay']         = '1' === $get( 'embedded_pay' );

		$banners = array();
		$raw_b   = isset( $_POST['banners'] ) && is_array( $_POST['banners'] ) ? wp_unslash( $_POST['banners'] ) : array(); // phpcs:ignore WordPress.Security.ValidatedSanitizedInput
		foreach ( $raw_b as $b ) {
			if ( ! is_array( $b ) ) {
				continue;
			}
			$img = isset( $b['image'] ) && is_scalar( $b['image'] ) ? esc_url_raw( trim( (string) $b['image'] ), array( 'https', 'http' ) ) : '';
			if ( '' === $img ) {
				continue;
			}
			$banners[] = array(
				'image' => $img,
				'title' => isset( $b['title'] ) && is_scalar( $b['title'] ) ? sanitize_text_field( (string) $b['title'] ) : '',
				'link'  => isset( $b['link'] ) && is_scalar( $b['link'] ) ? esc_url_raw( trim( (string) $b['link'] ) ) : '',
			);
			if ( count( $banners ) >= 20 ) {
				break;
			}
		}
		$new['banners'] = $banners;

		update_option( Dokan_App_Helpers::OPT_SETTINGS, $new, true );
		Dokan_App_REST::flush_config_cache();

		$msg = 'saved';
		if ( ! empty( $_POST['fcm_sa_clear'] ) ) {
			delete_option( Dokan_App_Helpers::OPT_FCM_SA );
			delete_transient( Dokan_App_Push::TOKEN_CACHE );
		} else {
			$sa = isset( $_POST['fcm_sa'] ) ? trim( (string) wp_unslash( $_POST['fcm_sa'] ) ) : ''; // phpcs:ignore WordPress.Security.ValidatedSanitizedInput -- JSON validated below.
			if ( '' !== $sa ) {
				$dec = json_decode( $sa, true );
				if ( is_array( $dec ) && ! empty( $dec['client_email'] ) && ! empty( $dec['private_key'] ) && ! empty( $dec['project_id'] ) && is_email( $dec['client_email'] ) ) {
					delete_option( Dokan_App_Helpers::OPT_FCM_SA );
					add_option( Dokan_App_Helpers::OPT_FCM_SA, wp_json_encode( $dec ), '', 'no' );
					delete_transient( Dokan_App_Push::TOKEN_CACHE );
				} else {
					$msg = 'sa_invalid';
				}
			}
		}
		self::back( $msg );
	}

	/**
	 * "بحث العملاء" tab: top searches, zero-result searches, index status.
	 */
	private static function render_search_tab() {
		$top    = Dokan_App_Search::top_searches( 30, false, 30 );
		$zero   = Dokan_App_Search::top_searches( 30, true, 30 );
		$status = Dokan_App_Search::index_status();
		$fmt    = function ( $ts ) {
			return $ts ? wp_date( 'Y-m-d H:i', $ts ) : '—';
		};
		$table  = function ( $rows, $zero_col ) use ( $fmt ) {
			if ( empty( $rows ) ) {
				echo '<p>لا توجد بيانات بعد.</p>';
				return;
			}
			echo '<table class="widefat striped" style="max-width:900px"><thead><tr><th>البحث</th><th>اللغة</th><th>عدد المرات</th><th>' . ( $zero_col ? 'بدون نتائج مطابقة' : 'منها بدون نتائج مطابقة' ) . '</th><th>آخر مرة</th></tr></thead><tbody>';
			foreach ( $rows as $r ) {
				echo '<tr><td>' . esc_html( $r['q'] ) . '</td><td>' . esc_html( $r['lang'] ) . '</td><td>' . (int) $r['count'] . '</td><td>' . (int) $r['zero'] . '</td><td>' . esc_html( $fmt( $r['last'] ) ) . '</td></tr>';
			}
			echo '</tbody></table>';
		};
		echo '<p class="description">ما يبحث عنه العملاء من التطبيق خلال آخر ٣٠ يومًا. "بدون نتائج مطابقة" تعني أن البحث لم يجد شيئًا أو عرض نتائج قريبة فقط — فرصة لإضافة منتج أو تحسين أسماء المنتجات.</p>';
		echo '<h2>أكثر ٣٠ عملية بحث</h2>';
		$table( $top, false );
		echo '<h2>أكثر ٣٠ بحث بدون نتائج</h2>';
		$table( $zero, true );
		?>
		<form method="post" action="<?php echo esc_url( admin_url( 'admin-post.php' ) ); ?>" onsubmit="return confirm('سيتم مسح سجل البحث بالكامل. متابعة؟');" style="margin-top:12px">
			<input type="hidden" name="action" value="dokan_app_clear_search_log">
			<?php wp_nonce_field( 'dokan_app_clear_search_log' ); ?>
			<?php submit_button( 'مسح', 'delete', 'submit', false ); ?>
		</form>
		<hr>
		<h2>فهرس البحث</h2>
		<table class="widefat striped" style="max-width:600px"><thead><tr><th>اللغة</th><th>المنتجات</th><th>العلامات التجارية</th><th>آخر بناء</th></tr></thead><tbody>
		<?php foreach ( $status as $lang => $st ) : ?>
			<tr><td><?php echo esc_html( $lang ); ?></td>
			<?php if ( $st ) : ?>
				<td><?php echo (int) $st['products']; ?></td><td><?php echo (int) $st['brands']; ?><?php echo $st['btax'] ? ' <code dir="ltr">' . esc_html( $st['btax'] ) . '</code>' : ''; ?></td><td><?php echo esc_html( $fmt( $st['built'] ) ); ?></td>
			<?php else : ?>
				<td colspan="3">لم يُبنَ بعد (يُبنى عند أول بحث)</td>
			<?php endif; ?>
			</tr>
		<?php endforeach; ?>
		</tbody></table>
		<form method="post" action="<?php echo esc_url( admin_url( 'admin-post.php' ) ); ?>" style="margin-top:8px">
			<input type="hidden" name="action" value="dokan_app_rebuild_search">
			<?php wp_nonce_field( 'dokan_app_rebuild_search' ); ?>
			<?php submit_button( 'إعادة بناء الفهرس الآن', 'secondary', 'submit', false ); ?>
		</form>
		<?php
	}

	/**
	 * Clear the search log.
	 */
	public static function clear_search_log() {
		if ( ! current_user_can( 'manage_woocommerce' ) ) {
			wp_die( esc_html__( 'ليس لديك صلاحية.', 'dokan-app' ), '', array( 'response' => 403 ) );
		}
		check_admin_referer( 'dokan_app_clear_search_log' );
		Dokan_App_Search::clear_log();
		Dokan_App_REST::flush_config_cache();
		self::back( 'log_clear', 0, 'search' );
	}

	/**
	 * Rebuild the search index now.
	 */
	public static function rebuild_search() {
		if ( ! current_user_can( 'manage_woocommerce' ) ) {
			wp_die( esc_html__( 'ليس لديك صلاحية.', 'dokan-app' ), '', array( 'response' => 403 ) );
		}
		check_admin_referer( 'dokan_app_rebuild_search' );
		Dokan_App_Search::cron_rebuild();
		self::back( 'reindexed', 0, 'search' );
	}

	/**
	 * Test the Claude connection.
	 */
	public static function test_claude() {
		if ( ! current_user_can( 'manage_woocommerce' ) ) {
			wp_die( esc_html__( 'ليس لديك صلاحية.', 'dokan-app' ), '', array( 'response' => 403 ) );
		}
		check_admin_referer( 'dokan_app_test_claude' );
		if ( '' === Dokan_App_Claude::api_key() ) {
			self::back( 'claude_nok' );
		}
		$r = Dokan_App_Claude::test();
		self::back( $r['ok'] ? 'claude_ok' : 'claude_bad', $r['ok'] ? 0 : (int) $r['code'] );
	}

	/**
	 * Broadcast.
	 */
	public static function broadcast() {
		if ( ! current_user_can( 'manage_woocommerce' ) ) {
			wp_die( esc_html__( 'ليس لديك صلاحية.', 'dokan-app' ), '', array( 'response' => 403 ) );
		}
		check_admin_referer( 'dokan_app_broadcast' );
		if ( ! Dokan_App_Push::is_configured() ) {
			self::back( 'push_off' );
		}
		$title = isset( $_POST['title'] ) ? sanitize_text_field( wp_unslash( $_POST['title'] ) ) : '';
		$body  = isset( $_POST['body'] ) ? sanitize_textarea_field( wp_unslash( $_POST['body'] ) ) : '';
		$pid   = isset( $_POST['product_id'] ) ? absint( $_POST['product_id'] ) : 0;
		if ( '' === $title || '' === $body ) {
			self::back( 'empty' );
		}
		$data = array( 'type' => 'promo' );
		if ( $pid ) {
			$data['product_id'] = (string) $pid;
		}
		$title_en = isset( $_POST['title_en'] ) ? sanitize_text_field( wp_unslash( $_POST['title_en'] ) ) : '';
		$body_en  = isset( $_POST['body_en'] ) ? sanitize_textarea_field( wp_unslash( $_POST['body_en'] ) ) : '';
		$app      = isset( $_POST['app'] ) ? sanitize_key( wp_unslash( $_POST['app'] ) ) : 'dokan';
		$apps     = 'all' === $app ? array( 'dokan', 'tanin', 'pets' ) : array( in_array( $app, array( 'dokan', 'tanin', 'pets' ), true ) ? $app : 'dokan' );
		$ok       = false;
		$sent     = 0;
		foreach ( $apps as $a ) {
			$d = $data;
			if ( 'all' === $app && 'dokan' !== $a ) {
				unset( $d['product_id'] ); // Product numbers belong to one store.
			}
			$r     = Dokan_App_Push::broadcast( $title, $body, $d, $title_en, $body_en, $a );
			$ok    = $ok || ! empty( $r['topic'] );
			$sent += max( 0, (int) $r['sent'] );
		}
		self::back( $ok ? 'sent' : 'sent_fail', $sent );
	}

	/**
	 * Test push to one customer by phone.
	 */
	/**
	 * Create (or check) the WhatsApp «login code» template on the store's own number, read from its
	 * support desk, and use it for app login codes once Meta approves it.
	 */
	public static function wa_template() {
		if ( ! current_user_can( 'manage_woocommerce' ) || ! check_admin_referer( 'dokan_app_wa_template' ) ) {
			wp_die( 'غير مسموح' );
		}
		list( $pnid, $token, $waba ) = Dokan_App_OTP::wa_from_support_desk();
		$name = sanitize_key( str_replace( array( '.', '-' ), '_', Dokan_App_Helpers::store_host() ) ) . '_login_code';
		$msg  = '';
		if ( '' === $token || '' === $waba ) {
			$msg = 'no-desk-credentials';
		} else {
			$api = 'https://graph.facebook.com/v21.0/' . rawurlencode( $waba ) . '/message_templates';
			$h   = array( 'Authorization' => 'Bearer ' . $token, 'Content-Type' => 'application/json' );
			$res = wp_remote_post(
				$api,
				array(
					'timeout' => 15,
					'headers' => $h,
					'body'    => wp_json_encode(
						array(
							'name'       => $name,
							'language'   => 'ar',
							'category'   => 'AUTHENTICATION',
							'components' => array(
								array( 'type' => 'BODY', 'add_security_recommendation' => true ),
								array( 'type' => 'FOOTER', 'code_expiration_minutes' => 10 ),
								array( 'type' => 'BUTTONS', 'buttons' => array( array( 'type' => 'OTP', 'otp_type' => 'COPY_CODE', 'text' => 'نسخ الرمز' ) ) ),
							),
						)
					),
				)
			);
			$code = is_wp_error( $res ) ? 0 : (int) wp_remote_retrieve_response_code( $res );
			$body = is_wp_error( $res ) ? array() : (array) json_decode( wp_remote_retrieve_body( $res ), true );
			// Created now, or it already exists: read its current status.
			$chk  = wp_remote_get( $api . '?name=' . rawurlencode( $name ), array( 'timeout' => 15, 'headers' => $h ) );
			$list = is_wp_error( $chk ) ? array() : (array) json_decode( wp_remote_retrieve_body( $chk ), true );
			$st   = '';
			foreach ( (array) ( $list['data'] ?? array() ) as $t ) {
				if ( isset( $t['name'] ) && $name === $t['name'] ) {
					$st = (string) ( $t['status'] ?? '' );
				}
			}
			if ( '' !== $st ) {
				$all                     = (array) get_option( Dokan_App_Helpers::OPT_SETTINGS, array() );
				$all['wa_template_name'] = $name;
				$all['wa_language']      = 'ar';
				update_option( Dokan_App_Helpers::OPT_SETTINGS, $all );
				$msg = $name . ': ' . $st;
			} else {
				$msg = 'HTTP ' . $code . ' ' . substr( (string) ( $body['error']['error_user_msg'] ?? $body['error']['message'] ?? '' ), 0, 160 );
			}
		}
		update_option( 'dokan_app_wa_tpl_status', $msg, false );
		wp_safe_redirect( admin_url( 'admin.php?page=' . self::SLUG . '&tab=settings' ) );
		exit;
	}

	public static function test_push() {
		if ( ! current_user_can( 'manage_woocommerce' ) ) {
			wp_die( esc_html__( 'ليس لديك صلاحية.', 'dokan-app' ), '', array( 'response' => 403 ) );
		}
		check_admin_referer( 'dokan_app_test_push' );
		if ( ! Dokan_App_Push::is_configured() ) {
			self::back( 'push_off' );
		}
		$phone = isset( $_POST['phone'] ) ? Dokan_App_Helpers::normalize_phone( sanitize_text_field( wp_unslash( $_POST['phone'] ) ) ) : '';
		$uid   = '' !== $phone ? Dokan_App_OTP::find_user_by_phone( $phone ) : 0;
		if ( $uid && empty( Dokan_App_Push::devices( $uid ) ) ) {
			// Same phone on more than one account (e.g. a driver account): use the one that has the app.
			global $wpdb;
			$last9 = Dokan_App_Helpers::last9( $phone );
			$ids   = $wpdb->get_col( $wpdb->prepare( "SELECT DISTINCT user_id FROM {$wpdb->usermeta} WHERE meta_key = %s", Dokan_App_Push::META_DEVICES ) ); // phpcs:ignore WordPress.DB
			foreach ( (array) $ids as $cand ) {
				foreach ( Dokan_App_Helpers::phone_meta_keys() as $k ) {
					if ( Dokan_App_Helpers::last9( (string) get_user_meta( (int) $cand, $k, true ) ) === $last9 ) {
						$uid = (int) $cand;
						break 2;
					}
				}
			}
		}
		if ( ! $uid ) {
			self::back( 'no_user' );
		}
		if ( empty( Dokan_App_Push::devices( $uid ) ) ) {
			self::back( 'no_device' );
		}
		$en = 'en' === Dokan_App_Helpers::user_lang( $uid );
		$n  = Dokan_App_Push::send_to_user( $uid, $en ? 'Test notification' : 'إشعار تجريبي', $en ? 'This is a test notification from ' . Dokan_App_Helpers::store_name() . ' 🐾' : 'هذا إشعار تجريبي من ' . Dokan_App_Helpers::store_name() . ' 🐾', array( 'type' => 'promo' ) );
		self::back( 'test_sent', $n );
	}
}
