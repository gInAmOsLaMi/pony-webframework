# webauth

Password hashing and session cookies for the Pony web framework. Passwords are
hashed with PBKDF2-SHA256 and a random salt; sessions are HMAC-signed cookies
over an opaque user identifier.

## Status

Beta.

## Installation

Consumed with `PONYPATH` or `ponyc -p`, not corral.

* Point `PONYPATH` at the repository's `packages/` directory, or pass `-p packages`.
* `use webauth = "webauth"` to include this package.
* `ponyc -p packages your-app.pony` to compile.

## Usage

```pony
use webauth = "webauth"
use webserver = "webserver"

actor Main
  new create(env: Env) =>
    try
      // Registration: hash the password.
      let hash = webauth.PasswordHash.hash("secret")?

      // Login: verify the password, then issue a session cookie.
      if webauth.PasswordHash.verify("secret", hash) then
        let key = webserver.CookieSigningKey.generate()?
        match webauth.Session.issue(key, "user-42")
        | let cookie: String val => /* set this as a cookie */ None
        | None => /* signing failed */ None
        end
      end

      // Each request: verify the session cookie.
      match webauth.Session.verify(key, cookie)
      | let user: String val => /* logged in as user */ None
      | webauth.InvalidSession => /* not logged in */ None
      end
    end
```

The hash string encodes its own parameters (`pbkdf2$sha256$<iterations>$<salt>$
<hash>`), so a verifier re-derives with the same parameters without a separate
store. Verification uses a constant-time compare. A malformed hash verifies as
false, never as a crash.

The session value is readable, not encrypted — the signature proves integrity,
not confidentiality. Keep it an opaque identifier, not sensitive data.