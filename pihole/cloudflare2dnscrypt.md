# Cloudflare (cloudflared) から dnscrypt-proxy への移行ガイド

Pi-hole のアップストリーム DNS を、Cloudflare 公式の `cloudflared`（proxy-dns）から、**dnscrypt-proxy** を使った **Cloudflare DoH（DNS over HTTPS）** 方式に変更した手順と設定の解説です。

---

## 1. 背景・移行の理由

### 従来構成（cloudflared）

- **cloudflared** コンテナが `proxy-dns` モードで動作
- アップストリームに Cloudflare の DoH（`https://1.1.1.1/dns-query` 等）を指定
- Pi-hole は `cloudflared#5053` を上流 DNS として利用

### 移行の動機

- Cloudflare のサービスやポリシー変更により、cloudflared に依存しづらくなる可能性への備え
- **dnscrypt-proxy** は Cloudflare 以外のリゾルバ（Quad9、AdGuard、Google など）にも簡単に切り替え可能
- 同じ「暗号化 DNS」の仕組みを、オープンなツールで維持できる

### 移行後の構成

```
クライアント → Pi-hole (53) → dnscrypt-proxy (5053) → Cloudflare DoH (1.1.1.1 / 1.0.0.1)
```

- Pi-hole: 広告ブロック・ローカル DNS・キャッシュ
- dnscrypt-proxy: 上流への暗号化（DoH のみ、または DNSCrypt+DoH）
- Cloudflare: 実際の名前解決（DoH で 443 経由）

---

## 2. 変更したファイル一覧

| ファイル | 操作 |
|----------|------|
| `docker-compose.yml` | cloudflared サービスを削除し、dnscrypt-proxy を追加。Pi-hole のアップストリーム・ポートを変更 |
| `dnscrypt-proxy/dnscrypt-proxy.toml` | **新規作成**。Cloudflare DoH 用の設定 |

---

## 3. docker-compose.yml の変更内容

### 削除したサービス: cloudflared

```yaml
# 削除前
cloudflared:
  container_name: cloudflared
  image: cloudflare/cloudflared:latest
  command: >
    proxy-dns
    --address 0.0.0.0
    --port 5053
    --upstream https://1.1.1.1/dns-query
    --upstream https://1.0.0.1/dns-query
  ...
```

### 追加したサービス: dnscrypt-proxy

- **イメージ**: `klutchell/dnscrypt-proxy:latest`（マルチアーキ・メンテナンスが活発）
- **設定**: ホストの `./dnscrypt-proxy` をコンテナの `/config` に読み取り専用でマウント
- ポートはコンテナ内の 5053 でリッスンし、Pi-hole とは Docker ネットワーク経由で通信（ホストに 5053 を公開しない）

```yaml
dnscrypt-proxy:
  container_name: dnscrypt-proxy
  image: klutchell/dnscrypt-proxy:latest
  restart: unless-stopped
  volumes:
    - ./dnscrypt-proxy:/config:ro
  networks:
    - dnsnet
  logging: ...
```

### Pi-hole 側の変更

| 項目 | 変更前 | 変更後 |
|------|--------|--------|
| アップストリーム | `FTLCONF_DNS_UPSTREAMS: "cloudflared#5053"` | `FTLCONF_DNS_UPSTREAMS: "dnscrypt-proxy#5053"` |
| 依存 | `depends_on: cloudflared` | `depends_on: dnscrypt-proxy` |
| ポート | `0.0.0.0:53`, `8053:80` | `127.0.0.1:53`, `127.0.0.1:8053:80` |

- **ポートを 127.0.0.1 にバインド**: プロジェクトルール（外部ポート開放禁止）に合わせ、DNS と Web UI をローカルホストのみにバインド。

---

## 4. dnscrypt-proxy.toml の設定解説

### リスン設定

```toml
listen_addresses = ['0.0.0.0:5053']
max_clients = 250
```

- コンテナ内で `0.0.0.0:5053` をリッスン。Pi-hole は同じ Docker ネットワークから `dnscrypt-proxy:5053` で参照する。

### プロトコル: DoH のみ

```toml
ipv4_servers = true
ipv6_servers = false
dnscrypt_servers = false
doh_servers = true
odoh_servers = false
```

- **DoH のみ使用**（`dnscrypt_servers = false`, `doh_servers = true`）。
- Cloudflare の「DoH を使う」という要件に合わせ、DNSCrypt は無効。
- IPv6 は未使用のため `ipv6_servers = false`。

### リゾルバ指定

```toml
disabled_server_names = []
server_names = ['cloudflare']
```

- `disabled_server_names` は空（Cloudflare を除外しない）。
- `server_names = ['cloudflare']` で Cloudflare の DoH（1.1.1.1 / 1.0.0.1 等）を利用。

### リゾルバリストのソース（必須）

`server_names = ['cloudflare']` を使うには、**公開リゾルバリストのソース**を設定する必要がある。未設定だと「None of the servers listed in the server_names list were found in the configured sources」で起動に失敗する。

- **配置**: `[sources.'public-resolvers']` は **ファイルの末尾** に書く。先頭や `listen_addresses` の直後に書くと、TOML の解釈で以降のキーが `sources` 配下に入り「Unsupported key in configuration file: [sources.public-resolvers.listen_addresses]」で落ちる。
- 公式の v3 リストと minisign キーをそのまま使う例:

```toml
[sources.'public-resolvers']
urls = ['https://raw.githubusercontent.com/DNSCrypt/dnscrypt-resolvers/master/v3/public-resolvers.md', 'https://download.dnscrypt.info/resolvers-list/v3/public-resolvers.md']
minisign_key = 'RWQf6LRCGA9i53mlYecO4IzT51TGPpvWucNSCh1CBM0QTaLn73Y7GFO3'
cache_file = 'public-resolvers.md'
```

### その他

- **require_nolog / require_nofilter**: ログを残さない・フィルタを強制しないリゾルバを選ぶ（Pi-hole がフィルタ役のため）。
- **bootstrap_resolvers**: リゾルバリスト取得用の従来 DNS（9.9.9.11, 8.8.8.8）。実際のユーザー問い合わせは DoH 経由で Cloudflare に送られる。
- **ボリューム `:ro`**: 読み取り専用マウントのため、コンテナ内でリゾルバリストのキャッシュファイルを書けない。起動のたびにリストを再取得する（ログに "Couldn't write cache file" が出るが動作には問題ない）。キャッシュを永続化したい場合は `docker-compose.yml` の `volumes` から `:ro` を外す。

---

## 5. DoH のみにした理由とその他の場合

**Cloudflare を DoH で使った場合**（本構成）:

- `doh_servers = true`, `dnscrypt_servers = false` で DoH のみ有効にしている。
- DoH は RFC 8484 で標準化され、ブラウザ・OS でも広くサポートされている。
- ポート 443 の HTTPS として扱われるため、多くのネットワークで通りやすい。

**その他の場合**:

- **DNSCrypt + DoH の両方**: `dnscrypt_servers = true`, `doh_servers = true` にすると、dnscrypt-proxy がリゾルバごとに利用可能な方式（多くの場合 DoH）を自動選択する。冗長性は上がるが、設定は DoH のみより複雑になる。
- **DNSCrypt のみ**: 一部のリゾルバは DNSCrypt 専用。`dnscrypt_servers = true`, `doh_servers = false` とし、`server_names` に DNSCrypt 対応の名前（公開リストを参照）を指定する。
- **Cloudflare 以外のリゾルバ**: Quad9 や AdGuard などは DoH/DNSCrypt 両対応のものが多い。`server_names` を差し替え、必要に応じて `doh_servers` / `dnscrypt_servers` を組み合わせる。詳細は [7. リゾルバを Cloudflare 以外にする場合](#7-リゾルバを-cloudflare-以外にする場合) を参照。

---

## 6. 運用手順

### 初回・移行時

```bash
cd ~/homeserver/pihole
docker compose down
docker compose up -d
```

### 動作確認

```bash
# dnscrypt-proxy のログ（"[cloudflare] OK (DoH)" と "live servers: 1" が出れば OK）
docker compose logs dnscrypt-proxy --tail 20

# Pi-hole 経由の名前解決（127.0.0.1:53 でリッスンしている前提）
dig @127.0.0.1 google.com +short
dig @127.0.0.1 pi.hole +short
# 広告ドメインが 0.0.0.0 で返ればブロック動作OK
dig @127.0.0.1 doubleclick.net +short
# または
nslookup cloudflare.com 127.0.0.1
```

dnscrypt-proxy が落ちていると Pi-hole の 53 は応答しない（FTL がアップストリームに依存するため）。先に `docker compose ps` で dnscrypt-proxy が Up であることを確認してから dig する。

### 設定変更後の再起動

```bash
docker compose restart dnscrypt-proxy
```

`dnscrypt-proxy.toml` を編集した場合は、上記で反映される（ボリュームでマウントしているため）。

---

## 7. リゾルバを Cloudflare 以外にする場合

将来、Cloudflare を使わず Quad9 や AdGuard などに切り替える場合の例。

- **dnscrypt-proxy.toml** で:
  - `server_names = ['quad9-dnscrypt-ip4-filter-pri', 'adguard-dns-doh']` などに変更
  - 必要なら `disabled_server_names = ['cloudflare', 'cloudflare-ipv6']` で Cloudflare を除外
- `docker compose restart dnscrypt-proxy` で反映。

Pi-hole の設定（`FTLCONF_DNS_UPSTREAMS`）はそのままでよい（あくまで上流は dnscrypt-proxy#5053）。

---

## 8. 参考リンク

- [dnscrypt-proxy - Configuration (Wiki)](https://github.com/DNSCrypt/dnscrypt-proxy/wiki/Configuration)
- [DNSCrypt 公開リゾルバ一覧](https://dnscrypt.info/public-servers/)
- [Cloudflare 1.1.1.1 - DNS over HTTPS](https://developers.cloudflare.com/1.1.1.1/encryption/dns-over-https/)
- [Pi-hole - dnscrypt-proxy (DoH) ガイド](https://docs.pi-hole.net/guides/dns/dnscrypt-proxy/)
