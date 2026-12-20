<?php
/**
 * "Download the app" on the store's website (Tanin, Pets.sa): App Store / Google Play buttons in the
 * footer, and a small card on phones inviting the visitor to the app. Dokan's own site has these in its theme.
 *
 * The App Store button appears only once the app is live on the Saudi App Store (checked twice a day),
 * so visitors never land on a missing page.
 *
 * @package DokanAppAPI
 */

defined( 'ABSPATH' ) || exit;

class Dokan_App_Site_Links {

	/** Store apps per site host. */
	private static function apps() {
		return (array) apply_filters(
			'dokan_app_site_links_apps',
			array(
				'alttanin.sa' => array(
					'play'   => 'sa.alttanin.app',
					'ios'    => '6848582590',
					'target' => '.tn-footer__about',
					'theme'  => 'tanin',
				),
				'pets.sa'     => array(
					'play'   => 'sa.pets.app',
					'ios'    => '6848583853',
					'target' => '.ps-footer__in > div:first-child',
					'theme'  => 'pets',
				),
			)
		);
	}

	public static function init() {
		if ( Dokan_App_Helpers::is_dokan() || is_admin() ) {
			return;
		}
		add_action( 'wp_footer', array( __CLASS__, 'render' ), 30 );
	}

	/** This site's app config, or null. */
	private static function app() {
		$host = preg_replace( '/^www\./', '', Dokan_App_Helpers::store_host() );
		$all  = self::apps();
		return isset( $all[ $host ] ) ? $all[ $host ] : null;
	}

	/** True once the iOS app is on the Saudi App Store (cached 12 h; a failed check is retried in 1 h). */
	private static function ios_live( $id ) {
		$key = 'dokan_app_ios_live_' . $id;
		$v   = get_transient( $key );
		if ( false !== $v ) {
			return 'y' === $v;
		}
		$res  = wp_remote_get( 'https://itunes.apple.com/lookup?country=sa&id=' . rawurlencode( $id ), array( 'timeout' => 4 ) );
		$body = is_wp_error( $res ) ? null : json_decode( wp_remote_retrieve_body( $res ), true );
		if ( ! is_array( $body ) || ! isset( $body['resultCount'] ) ) {
			set_transient( $key, 'n', HOUR_IN_SECONDS );
			return false;
		}
		$live = (int) $body['resultCount'] > 0;
		set_transient( $key, $live ? 'y' : 'n', $live ? 12 * HOUR_IN_SECONDS : HOUR_IN_SECONDS );
		return $live;
	}

	public static function render() {
		$app = self::app();
		if ( ! $app || ( function_exists( 'is_checkout' ) && is_checkout() && ! is_order_received_page() ) ) {
			return;
		}
		$play = 'https://play.google.com/store/apps/details?id=' . $app['play'];
		$ios  = ! empty( $app['ios'] ) && self::ios_live( $app['ios'] ) ? 'https://apps.apple.com/sa/app/id' . $app['ios'] : '';
		$name = Dokan_App_Helpers::store_name();
		$icon = (string) get_site_icon_url( 128 );

		$apple_svg  = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M16.37 12.6c-.02-2.2 1.8-3.26 1.88-3.31-1.03-1.5-2.62-1.7-3.18-1.73-1.35-.14-2.64.8-3.33.8-.69 0-1.74-.78-2.87-.76-1.47.02-2.83.86-3.59 2.17-1.53 2.66-.39 6.59 1.1 8.75.73 1.05 1.6 2.24 2.73 2.2 1.1-.05 1.51-.71 2.84-.71 1.32 0 1.7.71 2.86.69 1.18-.02 1.93-1.07 2.65-2.13.84-1.22 1.18-2.4 1.2-2.46-.03-.01-2.3-.88-2.32-3.51zM14.2 6.13c.6-.73 1.01-1.75.9-2.76-.87.04-1.92.58-2.54 1.31-.56.65-1.05 1.68-.92 2.67.97.08 1.96-.49 2.56-1.22z"/></svg>';
		$play_svg   = '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M3.6 2.3c-.2.2-.3.6-.3 1v17.4c0 .4.1.8.3 1l9.4-9.7L3.6 2.3zm10.8 8.3 2.6-2.7L5.4 1.4c-.3-.2-.6-.2-.9-.1l9.9 9.3zm0 2.8-9.9 9.3c.3.1.6.1.9-.1l11.6-6.5-2.6-2.7zm5.9-3.7-2.6-1.5-2.9 3 2.9 3 2.7-1.5c.8-.4.8-1.6-.1-2z"/></svg>';
		$btn_ios    = $ios ? '<a href="' . esc_url( $ios ) . '" target="_blank" rel="noopener" aria-label="App Store">' . $apple_svg . '<span><small>حمّله من</small><b>App Store</b></span></a>' : '';
		$btn_play   = '<a href="' . esc_url( $play ) . '" target="_blank" rel="noopener" aria-label="Google Play">' . $play_svg . '<span><small>احصل عليه من</small><b>Google Play</b></span></a>';

		if ( 'tanin' === $app['theme'] ) {
			$ft_bg = '#0B1712'; $ft_fg = '#fff'; $ft_bd = 'rgba(255,255,255,.28)';
			$c_bg  = '#fff'; $c_fg = '#10201A'; $c_btn = '#1B4332'; $c_sub = '#55635C'; $c_bd = '#E3E8E2';
		} else {
			$ft_bg = '#1134ED'; $ft_fg = '#fff'; $ft_bd = '#1134ED';
			$c_bg  = '#fff'; $c_fg = '#14183A'; $c_btn = '#1134ED'; $c_sub = '#5E6382'; $c_bd = '#E3E8FF';
		}
		?>
<style id="sa-app-css">
.sa-appft{margin-top:16px}
.sa-appft h3{font-size:14px;margin:0 0 8px;color:inherit;font-weight:700}
.sa-appft__row{display:flex;gap:8px;flex-wrap:wrap}
.sa-appft a,.sa-appcard__btns a{display:inline-flex;align-items:center;gap:8px;background:<?php echo esc_html( $ft_bg ); ?>;color:<?php echo esc_html( $ft_fg ); ?>!important;border:1px solid <?php echo esc_html( $ft_bd ); ?>;border-radius:10px;padding:6px 12px;text-decoration:none;min-width:140px;line-height:1.2}
.sa-appft svg,.sa-appcard__btns svg{width:20px;height:20px;flex:0 0 20px;fill:currentColor}
.sa-appft small,.sa-appcard__btns small{display:block;font-size:10px;opacity:.85}
.sa-appft b,.sa-appcard__btns b{display:block;font-size:14px}
.sa-appcard{position:fixed;left:10px;right:10px;bottom:12px;z-index:2147483000;display:flex;flex-wrap:wrap;align-items:center;gap:10px;padding:12px;background:<?php echo esc_html( $c_bg ); ?>;border:1px solid <?php echo esc_html( $c_bd ); ?>;border-radius:16px;box-shadow:0 10px 30px rgba(10,20,40,.22);font-size:13px;line-height:1.35;color:<?php echo esc_html( $c_fg ); ?>;transform:translateY(140%);transition:transform .35s ease;max-width:520px;margin:0 auto}
.sa-appcard.is-on{transform:translateY(0)}
html.sa-appcard-on .tn-wa-float,html.sa-appcard-on .ps-wabtn{opacity:0!important;visibility:hidden!important;pointer-events:none!important}
.sa-appcard__x{position:absolute;top:-10px;inset-inline-end:-6px;width:28px;height:28px;border-radius:50%;background:<?php echo esc_html( $c_fg ); ?>;color:#fff;border:2px solid #fff;font-size:17px;line-height:22px;padding:0;cursor:pointer}
.sa-appcard__ic{width:52px;height:52px;border-radius:12px;flex:0 0 52px;object-fit:cover}
.sa-appcard__tx{flex:1;min-width:0}
.sa-appcard__tx b{display:block;font-size:14px;margin-bottom:2px}
.sa-appcard__tx span{display:block;color:<?php echo esc_html( $c_sub ); ?>;font-size:12px}
.sa-appcard__btns{flex:0 0 100%;display:flex;gap:8px}
.sa-appcard__btns a{flex:1;justify-content:center;background:<?php echo esc_html( $c_btn ); ?>;border-color:<?php echo esc_html( $c_btn ); ?>;color:#fff!important;min-width:0}
@media (min-width:900px){.sa-appcard{display:none}}
</style>
<div class="sa-appft" id="sa-appft" hidden><h3>حمّل التطبيق</h3><div class="sa-appft__row"><?php echo $btn_ios . $btn_play; // phpcs:ignore WordPress.Security.EscapeOutput -- built above with esc_url. ?></div></div>
<div class="sa-appcard" id="sa-appcard" role="dialog" aria-label="<?php echo esc_attr( 'تطبيق ' . $name ); ?>" hidden>
	<button type="button" class="sa-appcard__x" aria-label="إغلاق">×</button>
	<?php if ( $icon ) : ?><img class="sa-appcard__ic" src="<?php echo esc_url( $icon ); ?>" alt="" width="52" height="52" loading="lazy"><?php endif; ?>
	<div class="sa-appcard__tx"><b><?php echo esc_html( 'تطبيق ' . $name ); ?></b><span>اطلب أسرع، تابع طلبك، ووصلتك العروض أول بأول.</span></div>
	<div class="sa-appcard__btns" data-ios="<?php echo $ios ? '1' : '0'; ?>"><?php echo $btn_ios . $btn_play; // phpcs:ignore WordPress.Security.EscapeOutput -- built above with esc_url. ?></div>
</div>
<script>
(function(){
	var ft=document.getElementById('sa-appft'),card=document.getElementById('sa-appcard');
	if(ft){var t=document.querySelector(<?php echo wp_json_encode( $app['target'] ); ?>)||document.querySelector('footer');if(t){t.appendChild(ft);ft.hidden=false;}}
	if(!card)return;
	var ua=navigator.userAgent||'',isAnd=/Android/i.test(ua),isIos=/iPhone|iPad|iPod/i.test(ua);
	var inApp=/; wv\)/.test(ua)||(isIos&&!/Safari\//.test(ua))||/ShopApp|FBAN|FBAV|Instagram/i.test(ua);
	var btns=card.querySelector('.sa-appcard__btns'),hasIos=btns.getAttribute('data-ios')==='1';
	if(inApp||!(isAnd||(isIos&&hasIos)))return;
	var k='sa_appcard_off',now=Date.now();
	try{var off=+localStorage.getItem(k)||0;if(now-off<7*864e5)return;}catch(e){}
	[].forEach.call(btns.querySelectorAll('a'),function(a){var lab=a.getAttribute('aria-label');if((isAnd&&lab==='App Store')||(isIos&&lab==='Google Play'))a.remove();});
	function hide(){card.classList.remove('is-on');document.documentElement.classList.remove('sa-appcard-on');try{localStorage.setItem(k,String(Date.now()));}catch(e){}setTimeout(function(){card.hidden=true;},400);}
	card.querySelector('.sa-appcard__x').addEventListener('click',hide);
	[].forEach.call(btns.querySelectorAll('a'),function(a){a.addEventListener('click',function(){try{localStorage.setItem(k,String(Date.now()));}catch(e){}});});
	setTimeout(function(){card.hidden=false;requestAnimationFrame(function(){card.classList.add('is-on');document.documentElement.classList.add('sa-appcard-on');});},4000);
})();
</script>
		<?php
	}
}
