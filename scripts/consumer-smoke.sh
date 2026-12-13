#!/usr/bin/env bash
# consumer-smoke.sh — the published modules build and behave, from the public proxy.
#
# A release is out only when a stranger can use it: this script plays that
# stranger. For each of the five modules it creates an empty module in a
# throwaway directory, fetches the module at the given version through
# proxy.golang.org and sum.golang.org with an empty module cache, and runs one
# small program against it. The programs live here because the five that
# proved the v0.6.3 + v0.7.2 release were written from scratch and were wrong
# three times before they proved anything.
#
#   scripts/consumer-smoke.sh v0.6.3 v0.7.2
#
# The first version is the nested-module train (entitytag, server, client,
# metrics); the second is the root module, which runs one minor ahead. Every
# module prints one OK line with the output its program gave. A module that
# does not build, or prints something else, fails the script with its log. It
# needs go and network access, takes about a minute, writes nothing into the
# repository, and keeps its directory when a module fails.

set -uo pipefail

nested="${1:-}"
root="${2:-}"

tmp=""
keep=0

keep_logs() {
	keep=1
	if [ -n "$tmp" ] && [ -d "$tmp" ]; then
		printf 'consumer-smoke: the logs are in %s\n' "$tmp" >&2
	fi
}

fail() {
	printf 'consumer-smoke: FAIL: %s\n' "$*" >&2
	keep_logs
	exit 1
}

# shellcheck disable=SC2329 # invoked by the EXIT trap below
cleanup() {
	if [ -n "$tmp" ] && [ -d "$tmp" ] && [ "$keep" = 0 ]; then
		chmod -R u+w "$tmp" 2>/dev/null
		if command -v trash >/dev/null 2>&1; then
			trash "$tmp"
		else
			printf 'consumer-smoke: left %s in place (no trash on PATH)\n' "$tmp" >&2
		fi
	fi
}
trap cleanup EXIT

for version in "$nested" "$root"; do
	[[ "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
		fail "usage: scripts/consumer-smoke.sh <nested version vX.Y.Z> <root version vX.Y.Z>"
done

cache="${XDG_CACHE_HOME:-$HOME/.cache}/etag"
mkdir -p "$cache" || fail "could not create $cache"
tmp="$(mktemp -d "$cache/consumer-smoke.XXXXXX")" || fail "mktemp failed"

# A stranger's environment: the public proxy and checksum database, an empty
# module cache, no workspace file, and whatever toolchain the modules ask for.
export GOTOOLCHAIN=auto
export GOPROXY=https://proxy.golang.org GOSUMDB=sum.golang.org
export GOPRIVATE='' GONOSUMDB='' GONOPROXY='' GOFLAGS=''
export GOWORK=off
export GOMODCACHE="$tmp/modcache"

failed=0

# smoke <module path> <version> <output the program must print>. The program
# arrives on standard input.
smoke() {
	local module="$1" version="$2" want="$3" room name out status
	name="${module##*/}"
	[ "$name" != "go-etag" ] || name=root
	room="$tmp/$name"
	mkdir -p "$room" || fail "could not create $room"
	cat >"$room/main.go"
	(
		cd "$room" || exit 1
		{
			go mod init smoke &&
				go get "$module@$version" &&
				go mod tidy
		} >log 2>&1 || exit 1
		go run . >out 2>&1
	)
	status=$?
	out="$(tail -n 1 "$room/out" 2>/dev/null)"
	if [ "$status" = 0 ] && [ "$out" = "$want" ]; then
		printf 'OK: %s@%s built from the public proxy and printed %s\n' "$module" "$version" "$want"
	else
		printf 'FAIL: %s@%s: exit %s, printed %s, want %s\n' "$module" "$version" "$status" "${out:-nothing}" "$want" >&2
		failed=1
	fi
}

prefix=github.com/larsartmann/go-etag

# A tag from the lenient list read, and a malformed If-Match value that must
# never match (RFC 9110 §13.1.1, strict since v0.6.3).
smoke "$prefix/entitytag" "$nested" 'true false' <<'GO'
package main

import (
	"fmt"

	etag "github.com/larsartmann/go-etag/entitytag"
)

func main() {
	tag, ok := etag.ParseETag(`"b"`)
	fmt.Println(ok && etag.MatchesIfNoneMatch(tag, `"a", "b"`), etag.MatchesIfMatch(tag, `not a list`))
}
GO

# A conditional GET answered with 304: one generated tag, one empty 304.
smoke "$prefix/server" "$nested" 'true true' <<'GO'
package main

import (
	"fmt"
	"net/http"
	"net/http/httptest"

	etag "github.com/larsartmann/go-etag/server"
)

func main() {
	handler := etag.New(etag.DefaultETagConfig())(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write([]byte("hello"))
	}))
	first := httptest.NewRecorder()
	handler.ServeHTTP(first, httptest.NewRequest(http.MethodGet, "/", nil))
	second := httptest.NewRequest(http.MethodGet, "/", nil)
	second.Header.Set("If-None-Match", first.Header().Get("ETag"))
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, second)
	fmt.Println(first.Code == http.StatusOK && first.Header().Get("ETag") != "",
		rec.Code == http.StatusNotModified && rec.Body.Len() == 0)
}
GO

# Two GETs through the transport, behind a handler that names a validator and
# answers a conditional request with 304: the second response is rebuilt from
# the cache and must still carry the body.
smoke "$prefix/client" "$nested" '1' <<'GO'
package main

import (
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"

	etagclient "github.com/larsartmann/go-etag/client"
)

func main() {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("ETag", `"abc"`)
		if r.Header.Get("If-None-Match") != "" {
			w.WriteHeader(http.StatusNotModified)

			return
		}
		_, _ = w.Write([]byte("hello"))
	}))
	defer server.Close()

	transport := etagclient.NewTransport(http.DefaultTransport, etagclient.Options{})
	client := server.Client()
	client.Transport = transport
	intact := 0
	for range 2 {
		resp, err := client.Get(server.URL)
		if err != nil {
			panic(err)
		}
		body, _ := io.ReadAll(resp.Body)
		_ = resp.Body.Close()
		if resp.StatusCode == http.StatusOK && string(body) == "hello" {
			intact++
		}
	}
	if intact != 2 {
		fmt.Println("bodies intact:", intact)

		return
	}
	fmt.Println(transport.Stats().Hits)
}
GO

# One computed tag, counted.
smoke "$prefix/metrics" "$nested" '1' <<'GO'
package main

import (
	"fmt"
	"net/http"
	"net/http/httptest"

	"github.com/larsartmann/go-etag/metrics"
	etag "github.com/larsartmann/go-etag/server"
)

func main() {
	cfg, counters := metrics.Attach(etag.DefaultETagConfig())
	handler := etag.New(cfg)(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write([]byte("hello"))
	}))
	handler.ServeHTTP(httptest.NewRecorder(), httptest.NewRequest(http.MethodGet, "/", nil))
	fmt.Println(counters.Snapshot().Generated)
}
GO

# The deprecated root shim still wraps the server middleware.
smoke "$prefix" "$root" 'true true' <<'GO'
package main

import (
	"fmt"
	"net/http"
	"net/http/httptest"

	etag "github.com/larsartmann/go-etag"
)

func main() {
	handler := etag.New(etag.DefaultETagConfig())(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		_, _ = w.Write([]byte("hello"))
	}))
	first := httptest.NewRecorder()
	handler.ServeHTTP(first, httptest.NewRequest(http.MethodGet, "/", nil))
	second := httptest.NewRequest(http.MethodGet, "/", nil)
	second.Header.Set("If-None-Match", first.Header().Get("ETag"))
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, second)
	fmt.Println(first.Code == http.StatusOK && first.Header().Get("ETag") != "",
		rec.Code == http.StatusNotModified && rec.Body.Len() == 0)
}
GO

[ "$failed" = 0 ] || fail "at least one module did not build or printed something else"
printf 'consumer-smoke: OK\n'
