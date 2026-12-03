# Grafana (ADR-0056): same pattern as belt_mcrn / behemoth_mcrn. proxied = false: TLS is passed through by
# HAProxy (SNI) to Pomerium on deimos.
resource "cloudflare_dns_record" "grafana_mcrn" {
  zone_id = data.cloudflare_zone.solsys_dev.id
  name    = "grafana.mcrn"
  type    = "CNAME"
  content = "dynamic.solsys.dev"
  ttl     = 300
  proxied = false
}
