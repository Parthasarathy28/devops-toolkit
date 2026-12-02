# Runbook: 403 Forbidden on section URLs of a static / prerendered site

**Symptoms:** `/blog/my-post` returns 200, but `/blog` and `/blog/` return 403.
Search Console reports them as errors or "Discovered, currently not indexed".

## Why it happens

Static site generators write each page as `build/<route>/index.html`. So `/blog`
is a **directory** that only contains subfolders. With

```nginx
try_files $uri $uri/index.html $uri/ =404;
```

`$uri/` matches the directory, `autoindex` is off, and nginx answers **403**.

## Check

```bash
for u in /blog /blog/ /blog/some-post; do
  curl -s -o /dev/null -w "$u %{http_code} %{redirect_url}\n" https://example.com$u
done
```

## Fix

Redirect each bare section to a real hub page - see `nginx/section-redirects.conf`.
Use exact-match patterns (`^/blog/?$`) so child pages are not affected.

## Test before going live

If nginx config is baked into the image, test the new config against the
**current** image in a throwaway container, on a spare port:

```bash
docker run -d --name nginx-test -p 127.0.0.1:3999:80 \
  -v "$PWD/nginx.conf:/etc/nginx/conf.d/default.conf:ro" <current-image>
docker exec nginx-test nginx -t
# run the curl loop against http://127.0.0.1:3999, then:
docker rm -f nginx-test
```

Also re-check: one child page, one static asset (`.js`), and the homepage stay 200.
