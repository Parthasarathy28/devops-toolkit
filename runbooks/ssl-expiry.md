# Runbook: SSL certificate expiring or expired

## Check every domain at once

```bash
./scripts/ssl-expiry-check.sh -f domains.txt
```

## Let's Encrypt (certbot)

```bash
sudo certbot renew --dry-run      # does auto-renew actually work?
systemctl list-timers | grep certbot
sudo certbot certificates          # what is installed and when it expires
```

Common reasons auto-renew silently fails:

- Port 80 blocked by the firewall or a security group (HTTP-01 challenge cannot reach the server).
- DNS now points somewhere else.
- nginx was never reloaded after renewal: add a deploy hook
  `--deploy-hook "systemctl reload nginx"`.

## Paid / wildcard certificates (manual renewal)

1. Put the expiry date in a calendar **3 weeks** ahead, and run the check from cron.
2. After installing the new cert, confirm the server actually serves it:
   ```bash
   echo | openssl s_client -connect example.com:443 -servername example.com 2>/dev/null \
     | openssl x509 -noout -subject -enddate
   ```
3. Check the key matches the certificate before reloading:
   ```bash
   openssl x509 -noout -modulus -in fullchain.pem | sha256sum
   openssl rsa  -noout -modulus -in privkey.pem   | sha256sum   # must be identical
   ```
4. If a vendor hosts a service on your domain, send them the key through a private
   channel only - never a group chat or email thread.
