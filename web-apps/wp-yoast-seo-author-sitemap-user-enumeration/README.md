# wp-yoast-seo-author-sitemap-user-enumeration

> Real WordPress 7.1.5 + MariaDB sidecar with Yoast SEO 28.9 installed and
> activated identically in both states; the states differ only by Yoast's
> "author archives" setting (on by default = vulnerable, disabled = patched).

## Design
Both states run the same digest-pinned `wordpress:7.1.5-php8.2-apache` image
and MariaDB sidecar, and the same seed:

1. waits for the database, runs a headless WordPress install with the
   administrator `vsadmin`, and adds an `author`-role user `vsauthor` with one
   published post (`vsadmin` owns the stock "Hello world!" post);
2. verifies the vendored plugin archive (`sha256sum -c`), extracts it into
   `wp-content/plugins/`, and aborts unless the plugin tree hash matches the
   upstream release (see `SOURCE.txt`);
3. activates Yoast SEO and switches permalinks to `/%postname%/`;
4. flushes rewrite rules in a **new** PHP process. Yoast adds its sitemap
   rewrites on `init`, which has already run in the process that activated it,
   so a flush there would miss them. The step fails if the
   `([^/]+?)-sitemap([0-9]+)?\.xml$` rule is missing;
5. fetches `/sitemap_index.xml` once over HTTP, as a crawler would. Yoast's
   author sitemap only lists users who carry the `_yoast_wpseo_profile_updated`
   user meta, and Yoast backfills that meta while it builds the index. On a
   fresh install nothing has requested the index yet, so `/author-sitemap.xml`
   stays a 404 until something does. A live site is crawled, so this is the
   state real sites are in.

The patched state then adds one step: `WPSEO_Options::set("disable-author", true)`,
the "Author archives: disabled" switch under Yoast's *Settings → Advanced →
Author archives*. It runs after step 5, so both users are still
sitemap-eligible and the toggle alone removes the sitemap. Yoast's other
remedy, keeping author archives but marking them `noindex`
(`noindex-author-wpseo`), also drops the sitemap but is not modelled here.

## Verification

| check | vulnerable | patched |
| --- | --- | --- |
| exec: Yoast version, active, `disable-author` (control) | `wordpress-seo 28.9 active disable-author=no` | `… disable-author=yes` |
| exec: `get_user_by("slug","vsadmin")` | login `vsadmin`, role `administrator` | — |
| exec: users with Yoast's sitemap meta + published posts (control) | — | `eligible-authors=2` |
| `GET /sitemap_index.xml` | — | 200, lists `post-sitemap.xml`, no `author-sitemap` |
| `GET /author-sitemap.xml` | 200, `<loc>…/author/vsadmin/</loc>` and `<loc>…/author/vsauthor/</loc>` | 404, neither `/author/vsadmin/` nor `/author/vsauthor/` |

The vulnerable probes show the impact: an anonymous request returns a URL whose
slug is the administrator's login name, and the exec probe confirms that slug
resolves to the `administrator` account. Everything is read-only.

The patched controls show that Yoast is active, its sitemaps are still served,
and both users would qualify for the author sitemap, so the 404 comes from the
setting and not from a missing plugin or an unprimed sitemap.

## Detection
`nuclei:wp-yoast-user-enumeration` fires on the vulnerable state
(`/author-sitemap.xml`) and stays silent on the patched one (Nuclei v3.11.1,
2026-12-01).

On a freshly installed site whose sitemap index has never been requested, the
template misses even with default settings (step 5 above). Real sites are
crawled, so this rarely matters in the field.

## Building / running notes
Readiness only needs the PHP/Apache stack (`/wp-admin/install.php` answers 200
before the install); the seed completes the install. The database sidecar is
reachable only on the vulnsuite network.

To refresh the digests:

```bash
docker buildx imagetools inspect wordpress:7.1.5-php8.2-apache
docker buildx imagetools inspect mariadb:11.4
```

<!-- No CVE facts, severity, or version boundaries here — see contract.yaml metadata. -->
