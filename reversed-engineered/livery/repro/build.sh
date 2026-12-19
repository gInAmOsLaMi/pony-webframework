#!/bin/sh
# Reproduce livery README quick-start failure (issue #1) on Linux/ponyc 0.78.2.
# Run as-is -> expects: "parameter type requires PubSub tag^" + HtmlTemplate/JsonValue errors.
# After adding PubSub + HTMLTemplate + json.JSONValue -> compiles and links clean.
ponyc -Dopenssl_3.0.x --debug --thin-lto \
  -p ~/aslacradio/ponylang/livery \
  -p ~/aslacradio/ponylang/mare \
  -p ~/aslacradio/ponylang/lori \
  -p ~/aslacradio/ponylang/templates \
  -p ~/aslacradio/ponylang/valbytes \
  -o ./out .
