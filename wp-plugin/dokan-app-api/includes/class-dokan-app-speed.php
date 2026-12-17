<?php
/**
 * Speed: let the server cache (LiteSpeed) public catalogue reads from the app, so they are answered
 * without starting WordPress. Only GET product / category lists and the app config are cached —
 * never the cart, checkout, orders or anything about a customer. The cache is cleared whenever a
 * product, its stock or a category changes, and expires on its own after a few minutes anyway.
 *
 * @package Dokan_App_API
 */

defined( 'ABSPATH' ) || exit;

class Dokan_App_Speed {

	const TAG = 'dokan_app_catalog';
	const TTL = 300;

	/** True once the current request is known to be a public catalogue read. */
	private static $public = false;

	/** Routes that are the same for every visitor (the app adds ?lang= so each language is its own entry). */
	const PUBLIC_ROUTES = array(
		'#^/wc/store/v1/products/?$#',
		'#^/wc/store/v1/products/\d+/?$#',
		'#^/wc/store/v1/products/categories/?$#',
		'#^/wc/store/v1/products/categories/\d+/?$#',
		'#^/wc/store/v1/products/brands/?$#',
		'#^/(?:dokan-app|shop-app)/v1/config/?$#',
	);

	public static function init() {
		add_filter( 'rest_post_dispatch', array( __CLASS__, 'mark_cacheable' ), 999, 3 );
		// WooCommerce's Store API defines DONOTCACHEPAGE on every call; lift it only for the
		// public catalogue reads marked below (the cart and checkout keep it).
		add_filter( 'litespeed_const_DONOTCACHEPAGE', array( __CLASS__, 'donotcachepage' ) );
		// A REST error/early exit never reaches rest_post_dispatch: be safe by default.
		add_filter( 'rest_pre_dispatch', array( __CLASS__, 'default_nocache' ), 0, 3 );

		// Anything that changes what the catalogue shows clears it at once.
		foreach ( array(
			'woocommerce_update_product',
			'woocommerce_new_product',
			'woocommerce_delete_product',
			'woocommerce_trash_product',
			'woocommerce_product_set_stock',
			'woocommerce_variation_set_stock',
			'woocommerce_product_set_stock_status',
			'woocommerce_variation_set_stock_status',
			'woocommerce_update_product_variation',
			'edited_product_cat',
			'created_product_cat',
			'delete_product_cat',
			'dokan_app_config_changed',
		) as $hook ) {
			add_action( $hook, array( __CLASS__, 'purge' ) );
		}
	}

	/**
	 * Public, successful GET of a catalogue route from the app → cacheable for TTL seconds.
	 */
	public static function mark_cacheable( $response, $server, $request ) {
		$public = ( $response instanceof WP_REST_Response )
			&& 200 === $response->get_status()
			&& self::is_candidate( $request );

		if ( ! $public ) {
			// Everything else in the REST API (cart, checkout, orders, accounts, the site's own
			// calls) is never cached, even with LiteSpeed's "Cache REST API" switched on.
			do_action( 'litespeed_control_set_nocache', 'dokan-app: private or non-catalogue REST call' );
			return $response;
		}

		self::$public = true;
		$headers = $response->get_headers();
		unset( $headers['Cart-Token'], $headers['Nonce'], $headers['Set-Cookie'] );
		$response->set_headers( $headers );
		$response->header( 'Cache-Control', 'public, max-age=60, s-maxage=' . self::TTL );
		$response->header( 'X-Dokan-App-Cache', 'public' );

		// LiteSpeed Cache plugin: make this response cacheable and tag it for purging.
		do_action( 'litespeed_control_set_cacheable', 'dokan-app catalogue' );
		do_action( 'litespeed_control_force_cacheable', 'dokan-app catalogue' );
		do_action( 'litespeed_control_force_public', 'dokan-app catalogue' );
		do_action( 'litespeed_control_set_ttl', self::TTL );
		do_action( 'litespeed_tag_add', self::TAG );

		return $response;
	}

	public static function donotcachepage( $value ) {
		return self::$public ? false : $value;
	}

	public static function default_nocache( $result, $server, $request ) {
		if ( self::is_candidate( $request ) ) {
			// LiteSpeed Cache hard-blocks every /wc/store/ route because the cart lives there.
			// Product and category lists carry no cart or customer data (and this request has no
			// cart token, nonce or login), so for these only, drop that block.
			self::unhook_store_api_block();
		} else {
			do_action( 'litespeed_control_set_nocache', 'dokan-app: private or non-catalogue REST call' );
		}
		return $result;
	}

	/**
	 * A main-request GET of a public catalogue route, from the app, naming its language, and
	 * carrying nothing personal (no login, cart token or nonce).
	 */
	private static function is_candidate( $request ) {
		// phpcs:disable WordPress.Security.NonceVerification
		return 'GET' === $request->get_method()
			&& self::is_public_route( $request->get_route() )
			&& ! empty( $_SERVER['HTTP_X_DOKAN_APP'] )
			&& isset( $_GET['lang'] )
			&& empty( $_SERVER['HTTP_AUTHORIZATION'] )
			&& empty( $_SERVER['REDIRECT_HTTP_AUTHORIZATION'] )
			&& empty( $_SERVER['HTTP_X_DOKAN_APP_TOKEN'] )
			&& empty( $_SERVER['HTTP_CART_TOKEN'] )
			&& empty( $_SERVER['HTTP_NONCE'] )
			&& empty( $_COOKIE )
			&& ! is_user_logged_in();
		// phpcs:enable
	}

	private static function unhook_store_api_block() {
		global $wp_filter;
		if ( empty( $wp_filter['rest_pre_dispatch'] ) ) {
			return;
		}
		foreach ( $wp_filter['rest_pre_dispatch']->callbacks as $priority => $callbacks ) {
			foreach ( $callbacks as $cb ) {
				$fn = $cb['function'];
				if ( is_array( $fn ) && isset( $fn[1] ) && 'nocache_store_api' === $fn[1] ) {
					remove_filter( 'rest_pre_dispatch', $fn, $priority );
				}
			}
		}
	}

	public static function purge() {
		static $done = false;
		if ( $done ) {
			return;
		}
		$done = true;
		do_action( 'litespeed_purge', self::TAG );
	}

	private static function is_public_route( $route ) {
		foreach ( self::PUBLIC_ROUTES as $re ) {
			if ( preg_match( $re, $route ) ) {
				return true;
			}
		}
		return false;
	}
}
