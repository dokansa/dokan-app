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
		'#^/dokan-app/v1/config/?$#',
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
			&& 'GET' === $request->get_method()
			&& 200 === $response->get_status()
			&& self::is_public_route( $request->get_route() )
			// Only requests that clearly come from the app and name their language.
			&& ! empty( $_SERVER['HTTP_X_DOKAN_APP'] ) // phpcs:ignore WordPress.Security.NonceVerification
			&& isset( $_GET['lang'] ); // phpcs:ignore WordPress.Security.NonceVerification

		if ( ! $public ) {
			// Everything else in the REST API (cart, checkout, orders, accounts, the site's own
			// calls) is never cached, even with LiteSpeed's "Cache REST API" switched on.
			do_action( 'litespeed_control_set_nocache', 'dokan-app: private or non-catalogue REST call' );
			return $response;
		}

		self::$public = true;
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
		if ( 'GET' !== $request->get_method() || ! self::is_public_route( $request->get_route() ) ) {
			do_action( 'litespeed_control_set_nocache', 'dokan-app: private or non-catalogue REST call' );
		}
		return $result;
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
