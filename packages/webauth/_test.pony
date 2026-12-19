use "pony_test"
use webserver = "webserver"

// Tests for aslacauth: password hashing/verification and session cookie
// issue/verify. These exercise the crypto paths (pbkdf2, constant-time
// compare, HMAC signing) without a network.

actor \nodoc\ Main is TestList
  new create(env: Env) =>
    PonyTest(env, this)

  new make() =>
    None

  fun tag tests(test: PonyTest) =>
    test(_TestHashVerifyRoundTrip)
    test(_TestVerifyWrongPassword)
    test(_TestVerifyMalformedHash)
    test(_TestSessionIssueVerifyRoundTrip)
    test(_TestSessionVerifyTampered)

// A password hashes and verifies against its own hash.
class \nodoc\ iso _TestHashVerifyRoundTrip is UnitTest
  fun name(): String => "aslacauth/hash_verify_round_trip"

  fun apply(h: TestHelper) =>
    h.long_test(10_000_000_000)
    let pw = "correct horse battery staple"
    try
      let hash = PasswordHash.hash(pw, 4_096)?
      h.assert_true(PasswordHash.verify(pw, hash), "correct password verifies")
      h.complete(true)
    else
      h.fail("hash raised")
      h.complete(false)
    end

// A wrong password does not verify.
class \nodoc\ iso _TestVerifyWrongPassword is UnitTest
  fun name(): String => "aslacauth/verify_wrong_password"

  fun apply(h: TestHelper) =>
    h.long_test(10_000_000_000)
    try
      let hash = PasswordHash.hash("right", 4_096)?
      h.assert_false(PasswordHash.verify("wrong", hash), "wrong password fails")
      h.complete(true)
    else
      h.fail("hash raised")
      h.complete(false)
    end

// A malformed hash string verifies as false (not a crash).
class \nodoc\ iso _TestVerifyMalformedHash is UnitTest
  fun name(): String => "aslacauth/verify_malformed_hash"

  fun apply(h: TestHelper) =>
    h.assert_false(PasswordHash.verify("pw", "not-a-valid-hash"), "malformed -> false")
    h.assert_false(PasswordHash.verify("pw", "pbkdf2$sha256$bad"), "too few parts -> false")
    h.complete(true)

// A session cookie issues and verifies back to the user identifier.
class \nodoc\ iso _TestSessionIssueVerifyRoundTrip is UnitTest
  fun name(): String => "aslacauth/session_issue_verify_round_trip"

  fun apply(h: TestHelper) =>
    try
      let key = webserver.CookieSigningKey.generate()?
      match Session.issue(key, "user-42")
      | let cookie: String val =>
        match Session.verify(key, cookie)
        | let user: String val =>
          h.assert_eq[String]("user-42", user, "session round-trips to user")
          h.complete(true)
        | InvalidSession =>
          h.fail("valid session rejected")
          h.complete(false)
        end
      | None =>
        h.fail("issue returned None")
        h.complete(false)
      end
    else
      h.fail("key generate raised")
      h.complete(false)
    end

// A tampered session cookie does not verify.
class \nodoc\ iso _TestSessionVerifyTampered is UnitTest
  fun name(): String => "aslacauth/session_verify_tampered"

  fun apply(h: TestHelper) =>
    try
      let key = webserver.CookieSigningKey.generate()?
      match Session.issue(key, "user-42")
      | let cookie: String val =>
        // Tamper: a completely different signed value. The signature will
        // not match, so verify must reject it.
        let tampered: String val = "user-99.bogussignature"
        match Session.verify(key, tampered)
        | let _: String val =>
          h.fail("tampered session accepted")
          h.complete(false)
        | InvalidSession =>
          h.assert_true(true, "tampered session rejected")
          h.complete(true)
        end
      | None =>
        h.fail("issue returned None")
        h.complete(false)
      end
    else
      h.fail("key generate raised")
      h.complete(false)
    end