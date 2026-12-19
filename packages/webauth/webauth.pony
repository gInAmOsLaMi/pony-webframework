"""
# aslacauth

Authentication and sessions for the aSLAC full-stack Pony web framework. Provides
password hashing (PBKDF2-SHA256 with a random salt), session cookies (HMAC-signed
with aslachobby's SignedCookie), and a small user-record type. Built on the crypto
stdlib package (pbkdf2, rand, constant-time compare) and aslachobby's SignedCookie.

```pony
use webauth = "webauth"

// Hash a password at registration time.
let hash = aslacauth.PasswordHash.hash("secret", 100_000)?
// -> "pbkdf2$sha256$100000$<salt-b64>$<hash-b64>"

// Verify a password at login time (constant-time compare).
if aslacauth.PasswordHash.verify("secret", hash) then
  // password correct
end

// Issue a session cookie after login.
let cookie = aslacauth.Session.issue(key, "user-42")
// Verify a session cookie on each request.
match aslacauth.Session.verify(key, cookie)
| let user: String val => // logged in as user
| aslacauth.InvalidSession => // not logged in
end
```

Linux only. No Corral; consume with PONYPATH or `ponyc -p`.
"""

use crypto = "crypto"
use "encode/base64"
use webserver = "webserver"

// The parameters of a PBKDF2-SHA256 hash, encoded in the hash string so a
// verifier can re-derive with the same parameters.
primitive \nodoc\ _Pbkdf2Params
  // The iteration count is stored in the hash string; this is the default.
  fun default_iterations(): U32 => 100_000
  // The derived-key length in bytes (256 bits).
  fun key_length(): USize => 32
  // The salt length in bytes (128 bits).
  fun salt_length(): USize => 16

// Password hashing and verification with PBKDF2-SHA256.
//
// The hash string format is `pbkdf2$sha256$<iterations>$<salt-b64>$<hash-b64>`,
// so a verifier can re-derive the key with the same parameters without storing
// them separately. Verification uses a constant-time compare so a timing
// attack cannot learn the hash byte by byte.
primitive PasswordHash
  // Hash a password with the given iteration count and a random salt. Returns
  // the encoded hash string, or raises if the CSPRNG or derivation fails.
  fun hash(
    password: String val,
    iterations: U32 = _Pbkdf2Params.default_iterations())
    : String val ?
  =>
    let salt = crypto.RandBytes(_Pbkdf2Params.salt_length())?
    let key =
      crypto.Pbkdf2Sha256(password, salt, iterations, _Pbkdf2Params.key_length())?
    let salt_b64: String val =
      Base64.encode_url[String iso](salt where pad = false)
    let key_b64: String val =
      Base64.encode_url[String iso](key where pad = false)
    "pbkdf2$sha256$" + iterations.string() + "$" + salt_b64 + "$" + key_b64

  // Verify a password against an encoded hash string. Returns true if the
  // password is correct. Uses a constant-time compare on the derived key.
  // Returns false (not an error) if the hash string is malformed — a malformed
  // hash is treated as "no match", never as a crash.
  fun verify(password: String val, encoded: String val): Bool =>
    match _parse(encoded)
    | let p: _ParsedHash =>
      let key =
        try
          crypto.Pbkdf2Sha256(
            password, p.salt, p.iterations, _Pbkdf2Params.key_length())?
        else
          return false
        end
      crypto.ConstantTimeCompare(key, p.key)
    | None =>
      false
    end

  // Parse an encoded hash string into its parts. Returns None if malformed.
  fun _parse(encoded: String val): (_ParsedHash val | None) =>
    let parts = encoded.split("$")
    if parts.size() < 5 then
      return None
    end
    // parts(0) = "pbkdf2", parts(1) = "sha256", parts(2) = iterations,
    // parts(3) = salt-b64, parts(4) = key-b64. Array.apply is partial, so
    // each access is guarded; a malformed hash yields None, never a crash.
    let scheme =
      try parts(0)?
      else return None
      end
    let kdf =
      try parts(1)?
      else return None
      end
    if (scheme != "pbkdf2") or (kdf != "sha256") then
      return None
    end
    let iterations =
      try
        let s = try parts(2)? else return None end
        s.u32()?
      else
        return None
      end
    let salt =
      try
        let s = try parts(3)? else return None end
        recover val Base64.decode_url[Array[U8] iso](s)? end
      else
        return None
      end
    let key =
      try
        let s = try parts(4)? else return None end
        recover val Base64.decode_url[Array[U8] iso](s)? end
      else
        return None
      end
    _ParsedHash(iterations, salt, key)

// The parsed parts of a hash string.
class val _ParsedHash
  let iterations: U32
  let salt: Array[U8] val
  let key: Array[U8] val

  new val create(iterations': U32, salt': Array[U8] val, key': Array[U8] val) =>
    iterations = iterations'
    salt = salt'
    key = key'

// Session cookies: issue and verify HMAC-signed session values.
//
// A session cookie is aslachobby's SignedCookie over the user identifier. The
// signature proves integrity (the value was issued by this server); the value
// is readable (not encrypted), so it should be an opaque identifier, not
// sensitive data.
primitive Session
  // Issue a session cookie value for the given user identifier. Returns the
  // signed string, or None if signing fails (e.g., crypto error).
  fun issue(key: webserver.CookieSigningKey, user: String val): (String val | None) =>
    match webserver.SignedCookie.sign(key, user)
    | let signed: String val => signed
    | let _: webserver.SignedCookieError => None
    end

  // Verify a session cookie value. Returns the user identifier on success, or
  // InvalidSession if the signature is missing, malformed, or tampered with.
  fun verify(key: webserver.CookieSigningKey, signed: String val): (String val | InvalidSession) =>
    match webserver.SignedCookie.verify(key, signed)
    | let user: String val => user
    | let _: webserver.SignedCookieError => InvalidSession
    end

// The error returned when a session cookie is not valid.
primitive InvalidSession