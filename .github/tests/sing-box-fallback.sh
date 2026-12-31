#!/usr/bin/env bash
set -euo pipefail
platform=${1:-darwin}
temporary=$(mktemp -d)
trap 'rm -rf "$temporary"' EXIT
store="$temporary/.local/share/gopass/stores/root"
mkdir -p "$store/jaist/cert" "$store/jaist/sso" "$store/easytier" "$store/sing-box"
touch "$store/jaist/cert/"{p12,password}.age "$store/jaist/sso/"{username,password}.age "$store/easytier/exit-ss-password.age" "$store/sing-box/clash-api-secret.age"
prefix="{{- \$ctx := deepCopy . -}}{{- \$_ := set \$ctx.chezmoi \"homeDir\" \"$temporary\" -}}{{- \$_ := set \$ctx.chezmoi \"os\" \"$platform\" -}}{{- \$_ := set \$ctx \"work\" false -}}{{- \$_ := set \$ctx \"headless\" true -}}{{- \$_ := set \$ctx \"hostname\" \"ci-host\" -}}"
render_config() {
    chezmoi execute-template --source . "$prefix{{ includeTemplate \"sing-box/config.tmpl\" (dict \"root\" \$ctx \"password\" (printf \"%s=\" (repeat 43 \"A\")) \"secret\" \"fixture-api\" \"tun\" (eq \$ctx.chezmoi.os \"darwin\")) }}" >"$temporary/config.json"
}
# Same render with the bastion's outbounds spliced in (placeholder string, as the Mac script does).
render_config_with_bastion() {
    chezmoi execute-template --source . "$prefix{{ includeTemplate \"sing-box/config.tmpl\" (dict \"root\" \$ctx \"password\" (printf \"%s=\" (repeat 43 \"A\")) \"secret\" \"fixture-api\" \"tun\" (eq \$ctx.chezmoi.os \"darwin\") \"bastion\" \"__BASTION_OUTBOUNDS__\") }}" >"$temporary/config-bastion.json"
}
render_config
if [ "$platform" = darwin ]; then
    # The mesh group exists only with a bastion and a TUN; its rule precedes ip_is_private.
    render_config_with_bastion
    jq -e '
      ([.outbounds[] | objects | select(.tag == "Mesh")] | length) == 1 and
      (.outbounds[] | objects | select(.tag == "Mesh") | .default == "EasyTier" and .outbounds == ["EasyTier","bastion"] and .interrupt_exist_connections == true) and
      ([.outbounds[] | objects | select(.tag == "EasyTier" and .type == "direct")] | length) == 1 and
      ([.route.rules[] | select(.outbound == "Mesh")] | length) == 1 and
      ((.route.rules | map(.outbound == "Mesh") | index(true)) < (.route.rules | map(.ip_is_private == true) | index(true)))
    ' "$temporary/config-bastion.json" >/dev/null
    jq -e '[.outbounds[] | objects | select(.tag == "Mesh")] | length == 0' "$temporary/config.json" >/dev/null
    # The mesh exits follow the Mesh group (campus address kept in bastion mode);
    # their bastion twins keep their own detour; without a Mesh group, no detour.
    jq -e '
      ([.outbounds[] | objects | select(.type == "shadowsocks" and (.tag | test(" via ") | not))] | length) > 0 and
      all(.outbounds[] | objects | select(.type == "shadowsocks" and (.tag | test(" via ") | not)); .detour == "Mesh") and
      all(.outbounds[] | objects | select(.type == "shadowsocks" and (.tag | test(" via bastion$"))); .detour == "bastion")
    ' "$temporary/config-bastion.json" >/dev/null
    jq -e 'all(.outbounds[] | objects | select(.type == "shadowsocks"); .detour == null)' "$temporary/config.json" >/dev/null
    printf 'ok - darwin: Mesh group only with a bastion, ahead of the private-range rule; mesh exits detour through it\n'
fi
if [ "$platform" = darwin ]; then
    jq -e '
      ([.dns.rules[] | select(.clash_mode == "direct-ipv4" and .domain_suffix == ["jaist.ac.jp"] and .action == "route" and .server == "remote")] | length) == 1 and
      ([.dns.rules[] | select(.clash_mode == "direct-ipv4" and .rule_set == ["geosite-category-scholar-!cn"] and .action == "route")] | length) == 1 and
      ([.dns.rules[] | select(.clash_mode == "direct-ipv4" and .action == "predefined" and .domain_keyword == null and .query_type == ["AAAA", "HTTPS", "SVCB"])] | length) == 1 and
      (.route.rules[-1] | .clash_mode == "direct-ipv4" and .ip_version == 6 and .action == "reject")
    ' "$temporary/config.json" >/dev/null
else
    jq -e '[.dns.rules[]?, .route.rules[] | select(.clash_mode == "direct-ipv4")] | length == 0' "$temporary/config.json" >/dev/null
fi
jq -e '[.outbounds[] | select(.tag == "jaist auto")] | length == 0' "$temporary/config.json" >/dev/null
jq -e '.outbounds[] | select(.tag == "jaist") | .default == "gpuserver" and .outbounds == ["gpuserver","nas","JAIST VPN","Egress"] and .interrupt_exist_connections == false' "$temporary/config.json" >/dev/null
jq -e '.outbounds[] | select(.tag == "Egress") | .interrupt_exist_connections == false' "$temporary/config.json" >/dev/null
# Rule-set refreshes follow Egress (a bare direct detour is FATAL at start).
jq -e '.http_clients == [{tag:"rule-sets",detour:"Egress"}] and .route.default_http_client == "rule-sets"' "$temporary/config.json" >/dev/null
jq -e '.outbounds[] | select(.tag == "jaist login") | .default == "gpuserver" and (.outbounds | index("JAIST VPN") | not) and .outbounds[:3] == ["gpuserver","nas","Egress"]' "$temporary/config.json" >/dev/null
jq -e '[.route.rules[] | select(.domain == ["auth.jaist.ac.jp","auth-cert.jaist.ac.jp"])] == [{domain:["auth.jaist.ac.jp","auth-cert.jaist.ac.jp"],outbound:"jaist login"}]' "$temporary/config.json" >/dev/null
test "$(jq -c -f .chezmoitemplates/sing-box/failover-routes.jq "$temporary/config.json")" = '{"tag":"jaist login","auto":["gpuserver","nas"]}'
chezmoi execute-template --source . "$prefix{{ includeTemplate \"private_dot_config/private_sing-box/openconnect-auto.json.tmpl\" \$ctx }}" >"$temporary/auth.json"
jq -e '.fallbacks == [{selector:"jaist",preferred:["gpuserver","nas"],fallback:"Egress",probeURL:"https://www.jaist.ac.jp/"}]' "$temporary/auth.json" >/dev/null
printf 'ok - %s: priority, manual choices, VPN-free login route and single ownership of failover\n' "$platform"
rm "$store/jaist/cert/p12.age"
render_config
jq -e '[.outbounds[] | select(.tag == "jaist auto")] | length == 0' "$temporary/config.json" >/dev/null
jq -c -f .chezmoitemplates/sing-box/failover-routes.jq "$temporary/config.json" | jq -se 'map(.tag) == ["jaist","jaist login"] and all(.auto == ["gpuserver","nas"])' >/dev/null
printf 'ok - %s: incomplete credentials retain existing mesh failover\n' "$platform"

# Exercise the real import and both renderers without reading or writing user keys.
mkdir -p "$temporary/.bootstrap"
cat >"$temporary/.bootstrap/gopass" <<'SH'
#!/bin/bash
set -eu
case "$1" in
    show) cat "$HOME/.local/share/gopass/stores/root/$3.age" ;;
    insert) cat >"$HOME/.local/share/gopass/stores/root/$4.age" ;;
    *) exit 1 ;;
esac
SH
chmod +x "$temporary/.bootstrap/gopass"
export PATH="$temporary/.bootstrap:$PATH"
export HOME="$temporary"
export DOTFILES_SKIP_BOOTSTRAP_HOOK=1
printf '%s\n' 192.0.2.1 >"$store/easytier/bastion-host.age"
printf '%s\n' 192.0.2.2 >"$store/easytier/bastion-secondary.age"
printf '%s\n' fixture >"$store/sing-box/clash-api-secret.age"
printf '%032d\n' 0 >"$store/easytier/exit-ss-password.age"
jq -n '["vless","hysteria2","anytls"] | map({type:.,server:"example.org",server_port:443,tls:{server_name:"example.org"}})' >"$temporary/export"
for slot in primary secondary; do
    bash dot_local/bin/executable_bastion-import "--$slot" "$temporary/export" >/dev/null
done
if bash dot_local/bin/executable_bastion-import "$temporary/export" 2>/dev/null; then exit 1; fi
prefix="$prefix{{- \$_ := set \$ctx.chezmoi \"sourceDir\" \"$temporary\" -}}"
if [ "$platform" = darwin ]; then
    chezmoi execute-template --source . "$prefix{{ includeTemplate \".chezmoiscripts/run_after_24_sing-box.sh.tmpl\" \$ctx }}" >"$temporary/render"
    # Stop before installation, validation here uses fixture credentials.
    awk '/^config=/{exit} {print}' "$temporary/render" >"$temporary/prepare"
    (
        source "$temporary/prepare" >/dev/null
        render_config
    ) >"$temporary/dual.json"
    jq -e 'any(.route.rules[]; .outbound=="Direct" and (.ip_cidr // [] | index("192.0.2.2/32")))' "$temporary/dual.json" >/dev/null
else
    prefix="$prefix{{- \$_ := set \$ctx \"easytierMember\" \"arch\" -}}"
    chezmoi execute-template --source . "$prefix{{ includeTemplate \"private_dot_config/private_sing-box/private_config.json.tmpl\" \$ctx }}" >"$temporary/dual.json"
    chezmoi execute-template --source . "$prefix{{ includeTemplate \".chezmoiscripts/run_after_23_easytier-node.sh.tmpl\" \$ctx }}" >"$temporary/unit"
    grep -q -- '--p2p-only false' "$temporary/unit"
    grep -q -- '--peers tcp://192.0.2.2:11010 tcp://192.0.2.1:11010' "$temporary/unit"
fi
jq -e '
    (.outbounds | map(.tag)) as $tags |
    any(.outbounds[]; .tag=="bastion" and .type=="selector" and .default=="Auto" and (.outbounds|length)==7 and (.outbounds - $tags == [])) and
    any(.outbounds[]; .tag=="Auto" and .type=="urltest" and (.outbounds|unique|length)==6 and (.outbounds - $tags == [])) and
    ([.outbounds[] | select(.tag|startswith("Vultr ")) | select(.server=="192.0.2.2" and .tls.server_name=="example.org")] | length)==3
' "$temporary/dual.json" >/dev/null
printf 'ok - %s: independent bastion imports, six protocols and Auto\n' "$platform"
