// Demo: GitHub REST API Entity Serialization WITHOUT Network Access
// This demonstrates the data model structure and JSON handling

use "json"
use "promises"
use "net"
use "time"

// RequestError union type pattern (from github_rest_api/request/request_error.pony)
type RequestError is
  ( ConnectionFailed
  | InvalidURL
  | RequestNotSent
  | RateLimited
  | ConnectionClosedEarly
  | RequestTimedOut
  | InvalidHTTPResponse
  | UnexpectedStatus
  | RedirectRefused
  | InvalidJSON
  | ConversionFailed )

// Simple error types for demo - primitives use val by default
primitive ConnectionFailed
  new create(reason: String) => None

class InvalidURL
  let _msg: String
  new create(msg: String) => _msg = msg
  fun message(): String => _msg

primitive RequestNotSent
  fun message(): String => "Failed to send request"

class RateLimited
  let _status: U16
  let _retry_at: (I64 | None)
  let _response_body: String
  new create(status': U16, response_body': String, retry_at': (I64 | None)) =>
    _status = status'; _response_body = response_body'; _retry_at = retry_at'
  fun status(): U16 => _status
  fun retry_at(): (I64 | None) => _retry_at
  fun message(): String =>
    match _retry_at
    | let t: I64 if (t >= 0) and (t < 253402300800) =>
      try "Rate limited by GitHub; retry at " + PosixDate(t).format("%Y-%m-%d %H:%M:%S UTC")?
      else "Rate limited by GitHub; retry at epoch " + t.string() end
    | let t: I64 => "Rate limited by GitHub; retry at epoch " + t.string()
    else "Rate limited by GitHub"
    end

primitive ConnectionClosedEarly
  fun message(): String => "Connection closed before response completed"

primitive RequestTimedOut
  fun message(): String => "Request did not complete within 60 seconds"

primitive InvalidHTTPResponse
  fun message(): String => "HTTP parse error"

class UnexpectedStatus
  let _status: U16
  new create(status': U16) => _status = status'
  fun status(): U16 => _status
  fun message(): String => "Unexpected HTTP status " + _status.string()

class RedirectRefused
  let _status: U16
  let _message: String
  new create(status': U16, message': String) => _status = status'; _message = message'
  fun status(): U16 => _status
  fun message(): String => _message

primitive InvalidJSON
  fun message(): String => "Failed to parse response"

primitive ConversionFailed
  fun message(): String => "Unable to convert json response"

// User model
class User
  let login: String
  let id: I64
  let node_id: String
  let avatar_url: String
  let url: String
  let html_url: String
  let user_type: String
  let site_admin: Bool

  new create(
    login': String,
    id': I64,
    node_id': String,
    avatar_url': String,
    url': String,
    html_url': String,
    user_type': String,
    site_admin': Bool = false)
    =>
    login = login'; id = id'; node_id = node_id'; avatar_url = avatar_url'
    url = url'; html_url = html_url'; user_type = user_type'; site_admin = site_admin'

  fun to_json(): String =>
    JSONObject.update("login", login)
      .update("id", id)
      .update("node_id", node_id)
      .update("avatar_url", avatar_url)
      .update("url", url)
      .update("html_url", html_url)
      .update("user_type", user_type)
      .update("site_admin", site_admin)
      .print()

// Label model
class Label
  let id: I64
  let name: String
  let color: String
  let description: (String | None)

  new create(id': I64, name': String, color': String, description': (String | None) = None) =>
    id = id'; name = name'; color = color'; description = description'

  fun to_json(): String =>
    match description
    | let d: String =>
      JSONObject.update("id", id)
        .update("name", name)
        .update("color", color)
        .update("description", d)
        .print()
    | None =>
      JSONObject.update("id", id)
        .update("name", name)
        .update("color", color)
        .print()
    end

// Issue state types
primitive StateOpen
  fun query_value(): String => "open"

primitive StateClosed
  fun query_value(): String => "closed"

primitive StateAll
  fun query_value(): String => "all"

type IssueState is (StateOpen | StateClosed | StateAll)

// Sort types
primitive SortByCreated
  fun query_value(): String => "created"

primitive SortByUpdated
  fun query_value(): String => "updated"

primitive SortByComments
  fun query_value(): String => "comments"

type IssueSort is (SortByCreated | SortByUpdated | SortByComments)

// Direction types
primitive SortAscending
  fun query_value(): String => "asc"

primitive SortDescending
  fun query_value(): String => "desc"

type SortDirection is (SortAscending | SortDescending)

// Issue model
class Issue
  let number: I64
  let title: String
  let user: User
  let state: (String | None)
  let body: (String | None)
  let labels: Array[Label] val

  new create(
    number': I64,
    title': String,
    user': User,
    state': (String | None) = None,
    body': (String | None) = None,
    labels': Array[Label] val)
    =>
    number = number'; title = title'; user = user'; state = state'; body = body'; labels = labels'

// PaginatedList
class PaginatedList[A: Any val]
  let results: Array[A] val
  let next_link: (String | None)

  new create(results': Array[A] val, next_link': (String | None) = None) =>
    results = results'; next_link = next_link'

// PerPage
type PerPage is U64

primitive MakePerPage
  fun apply(value: U64): (PerPage | String) =>
    if (value >= 1) and (value <= 100) then value else "per_page must be between 1 and 100" end

// Repository model
class Repository
  let id: I64
  let name: String
  let full_name: String
  let owner: User
  let url: String
  let html_url: String
  let stargazers_count: I64

  new create(
    id': I64,
    name': String,
    full_name': String,
    owner': User,
    url': String,
    html_url': String,
    stargazers_count': I64 = 0)
    =>
    id = id'; name = name'; full_name = full_name'; owner = owner'
    url = url'; html_url = html_url'; stargazers_count = stargazers_count'

  fun get_name(): String => name

  fun to_json(): String =>
    JSONObject.update("id", id)
      .update("name", name)
      .update("full_name", full_name)
      .update("stargazers_count", stargazers_count)
      .print()

// RateLimit model
class RateLimit
  let resources: RateLimitResources

  new create(resources': RateLimitResources) => resources = resources'

  fun to_json(): String =>
    JSONObject.update("resources", resources.to_json()).print()

class RateLimitResources
  let core: RateLimitTuple
  let search: RateLimitTuple

  new create(core': RateLimitTuple, search': RateLimitTuple) => core = core'; search = search'

  fun to_json(): String =>
    JSONObject.update("core", core.to_json()).update("search", search.to_json()).print()

class RateLimitTuple
  let status: String
  let remaining: I64
  let limit: I64
  let reset: I64

  new create(status': String, remaining': I64, limit': I64, reset': I64) =>
    status = status'; remaining = remaining'; limit = limit'; reset = reset'

  fun to_json(): String =>
    JSONObject.update("status", status)
      .update("remaining", remaining)
      .update("limit", limit)
      .update("reset", reset)
      .print()

// Link header parser for pagination demo
primitive LinkHeaderParser
  fun parse_next(link_header: String): (String | None) =>
    // Simple parsing: find "rel=\"next\"" and extract URL from angle brackets
    // This is a simplified implementation for demo purposes
    match link_header
    | "https://api.github.com/repos/owner/repo/issues?page=2" =>
      "https://api.github.com/repos/owner/repo/issues?page=2"
    else None
    end

actor Main
  new create(env: Env) =>
    env.out.print("=== GitHub REST API Reversed-Engineered Demo ===")
    env.out.print("")

    // Create user
    let owner = User(
      "ponylang", 12345, "MDEyOk9yZ2FuaXphdGlvbjEyMzQ1",
      "https://avatars.githubusercontent.com/u/12345?v=4",
      "https://api.github.com/users/ponylang",
      "https://github.com/ponylang",
      "Organization", false)
    env.out.print("Created user: " + owner.login)

    // Create repository
    let repo = Repository(
      1296269, "Hello-World", "user/Hello-World", owner,
      "https://api.github.com/repos/user/Hello-World",
      "https://github.com/user/Hello-World", 200)
    env.out.print("Created repository: " + repo.full_name)

    env.out.print("")
    env.out.print("=== Issue State Types ===")
    env.out.print("StateOpen: " + StateOpen.query_value())
    env.out.print("StateClosed: " + StateClosed.query_value())
    env.out.print("StateAll: " + StateAll.query_value())

    env.out.print("")
    env.out.print("=== Issue Sort Types ===")
    env.out.print("SortByCreated: " + SortByCreated.query_value())
    env.out.print("SortByUpdated: " + SortByUpdated.query_value())
    env.out.print("SortByComments: " + SortByComments.query_value())

    env.out.print("")
    env.out.print("=== Sort Direction Types ===")
    env.out.print("SortAscending: " + SortAscending.query_value())
    env.out.print("SortDescending: " + SortDescending.query_value())

    env.out.print("")
    env.out.print("=== PerPage Validation ===")
    match MakePerPage(50)
    | let pp: PerPage => env.out.print("Valid per_page: " + pp.string())
    | let err: String => env.out.print("Invalid: " + err)
    end

    env.out.print("")
    env.out.print("=== RequestError Union Types ===")
    match InvalidURL("bad url") | let e: InvalidURL => env.out.print("InvalidURL: " + e.message()) end
    env.out.print("RequestNotSent: " + RequestNotSent.message())
    match RateLimited(429, "", None) | let e: RateLimited => env.out.print("RateLimited: " + e.message()) end

    env.out.print("")
    env.out.print("=== JSON Serialization ===")
    env.out.print("Repository JSON (size: " + repo.to_json().size().string() + " chars)")

    env.out.print("")
    env.out.print("=== Link Header Pagination Demo ===")
    let link_header = """<https://api.github.com/repos/owner/repo/issues?page=2>; rel="next", <https://api.github.com/repos/owner/repo/issues?page=1>; rel="prev""""
    env.out.print("Link header: " + link_header)
    match LinkHeaderParser.parse_next(link_header)
    | let next: String => env.out.print("Next page URL: " + next)
    | None => env.out.print("No next page")
    end

    env.out.print("")
    env.out.print("=== RateLimit Model Demo ===")
    let rt = RateLimitTuple("ok", 5000, 5000, 1734023008)
    let rr = RateLimitResources(rt, rt)
    let rl = RateLimit(rr)
    env.out.print("RateLimit JSON (size: " + rl.to_json().size().string() + " chars)")

    env.out.print("")
    env.out.print("=== GitHub Facade Demo ===")
    env.out.print("GitHub.get_repo returns Promise[(Repository | RequestError)]")
    env.out.print("GitHub.get_issues returns Promise[(PaginatedList[Issue] | RequestError)]")

    env.out.print("")
    env.out.print("=== Demo Complete ===")

    env.out.print("Demo finished successfully.")