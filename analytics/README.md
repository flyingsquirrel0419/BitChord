# BitChord opt-in usage service

This independent service accepts a single JSON report per active installation per UTC day. It does not read playback history or accept log uploads. The public endpoints are GET /health and POST /v1/usage. Request size is capped at 1 KiB. The coarse global limit is 20 requests per second. No request or IP logging is configured. Keep reverse proxy access logging disabled. The public collector is unauthenticated, so all counts are estimates and can be inflated. Do not use them for billing.

Build with `cargo test --locked --release && cargo build --locked --release`. Install the binary in /usr/local/bin. The systemd unit runs with a dynamic user and a private SQLite WAL database. Supply an IP or hostname TLS certificate and key at the LoadCredential paths. The sample timer assumes standalone Certbot under /opt/bitchord-acme with the corresponding configuration and port 80 available at renewal. Enable bitchord-usage.service and bitchord-renew.timer. Check the certificate expiry independently. Keep control of the address embedded in the app for the life of the build.

## Counting rules

The collector uses separate random daily, ISO calendar week and calendar month tokens. The seen table contains only period, token and expiry. Expiry runs every 15 minutes at day +2, +8 and +32 UTC, respectively. Do not back up this table. The totals table retains counters by date, app version, channel and one metric at a time. No per-installation report is stored. Back up only totals. A new participant is a first successful report after opting in. Reinstalling or toggling can change counts. Weekly return is a device indication of participating in the preceding ISO week. Weekly and monthly totals are attributed to the first version observed in that period. Feature counts describe enabled settings. Duration ranges refer to the preceding UTC day on returning installations and are approximate. A missing source registry or day is unknown.

The optional numeric build (1–999999) is a separate daily distribution. Older clients count as unknown. Updating mid-day does not generate a second report. Deploy the collector before clients that send build numbers.

The example payload is synthetic. Use a temporary working directory for tests, never send synthetic events to production.

## Private dashboard

Install dashboard.py, dashboard.html and labels.txt as root-owned, read-only files in /opt/bitchord-report. Create /var/lib/bitchord-reports with mode 0750, owner root and a private operator group (the sample uses ubuntu). Install the report units and enable the timer. Open Analytics.html locally as the operator or copy it through authenticated SSH. There is no HTTP dashboard or external script. Protect any exported HTML or CSV as operational data. A snapshot is regenerated every five minutes. The date filter affects the trend, new participants, CSV and distributions. Calendar cards are anchored to the snapshot date. Run `python3 -B -m unittest test_dashboard`.
