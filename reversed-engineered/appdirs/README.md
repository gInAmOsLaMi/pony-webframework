# appdirs - Reverse-Engineered Implementation

## Overview

`appdirs` provides platform-specific user directory detection for Pony applications. It helps applications follow the conventions of each platform:

- **Linux/Unix**: Follows the [XDG Base Directory Specification](https://specifications.freedesktop.org/basedir-spec/basedir-spec-latest.html)
- **macOS**: Uses `~/Library/` subdirectories
- **Windows**: Uses Known Folders API

This reverse-engineered implementation is based on:
- The Python [appdirs library](https://github.com/ActiveState/appdirs)
- The [ponylang/appdirs](https://github.com/ponylang/appdirs) implementation

## What I Studied

### Upstream Architecture

The upstream implementation has three main components:

1. **`AppDirs` class** - Main interface for directory detection
2. **`KnownFolderIds` primitive** - Windows Known Folder GUIDs
3. **`KnownFolders` primitive** - Windows API wrapper for folder resolution

### Key Design Decisions in Upstream

#### 1. Platform Detection Strategy

The upstream uses a four-state platform enum:

```pony
type _Platform is
  (_Osx | _OsxAsUnix | _Unix | _Windows)
```

This allows macOS to be treated as Unix when needed (via `osx_as_unix` flag), which is useful for development environments that prefer XDG conventions.

#### 2. Environment Variable Handling

The upstream reads environment variables at construction time:

```pony
_home =
  ifdef windows then
    try Path.clean(KnownFolders(KnownFolderIds.profile())?) end
  else
    try _env_vars("HOME")? end
  end
```

**Bug prevention**: By caching `_home` at construction, the upstream avoids:
- Multiple environment variable lookups
- Inconsistent state if environment changes during runtime
- Performance overhead on repeated calls

#### 3. Path Construction Pattern

The upstream uses a consistent pattern for each directory type:

```pony
fun user_data_dir(): String ? =>
  let os_specific_dir =
    match \exhaustive\ _platform
    | _Osx => ...
    | _OsxAsUnix | _Unix => _unix_user_data_dir()?
    | _Windows => ...
    end
  match \exhaustive\ _app_version
  | None => os_specific_dir
  | let v: String => Path.join(os_specific_dir, v)
  end
```

**Key insight**: Version suffix is applied *after* platform-specific logic, preventing bugs where version might be duplicated or misplaced.

#### 4. XDG Specification Compliance

For Unix platforms, the upstream follows XDG strictly:

- `user_data_dir`: `$XDG_DATA_HOME` or `~/.local/share/<AppName>`
- `user_config_dir`: `$XDG_CONFIG_HOME` or `~/.config/<AppName>`
- `user_cache_dir`: `$XDG_CACHE_HOME` or `~/.cache/<AppName>`
- `user_state_dir`: `$XDG_STATE_HOME` or `~/.local/state/<AppName>`
- `user_log_dir`: Under cache dir + `/log` (opinionated)

#### 5. Tilde Expansion

The upstream expands `~` in environment variables:

```pony
fun _expand_user(path: String): String ? =>
  (_home as String).join(path.split_by("~").values())
```

**Why this matters**: Environment variables like `XDG_DATA_HOME=~/custom/data` should work, but naive implementations would treat `~` literally.

### Platform-Specific Patterns

#### macOS (Library Structure)

```
~/Library/Application Support/<AppName>  # user data
~/Library/Preferences/<AppName>          # user config
~/Library/Caches/<AppName>               # user cache
~/Library/Logs/<AppName>                 # user logs
/Library/Application Support/<AppName>   # site data
/Library/Preferences/<AppName>           # site config
```

#### Unix (XDG)

```
$XDG_DATA_HOME/<AppName>     # defaults to ~/.local/share/<AppName>
$XDG_CONFIG_HOME/<AppName>   # defaults to ~/.config/<AppName>
$XDG_CACHE_HOME/<AppName>    # defaults to ~/.cache/<AppName>
$XDG_STATE_HOME/<AppName>    # defaults to ~/.local/state/<AppName>
```

#### Windows (Known Folders)

```
%LOCALAPPDATA%\<AppAuthor>\<AppName>      # user data (non-roaming)
%APPDATA%\<AppAuthor>\<AppName>           # user data (roaming)
%ProgramData%\<AppAuthor>\<AppName>       # site data
```

## My Reverse-Engineered Implementation

### Structure

```pony
primitive OsPlatform      // Platform detection
primitive PathJoin        // Path construction utility
class AppDirs             // Main interface
```

### Key Features

1. **Platform-specific detection** using `ifdef` compile-time conditionals
2. **XDG compliance** for Unix platforms
3. **macOS Library structure** support
4. **Tilde expansion** for environment variables
5. **Version suffix support** (optional)

### Design Decisions

#### 1. Capability Safety

Pony's type system enforces capability safety. The implementation uses:

- `val` for immutable data that can be shared
- `recover` for building immutable collections
- `consume` for transferring ownership

#### 2. Error Handling

All directory methods return `String ?` (partial functions that can raise errors):

```pony
fun user_data_dir(): String ? =>
```

This prevents bugs where:
- Home directory is not set
- Required environment variables are missing
- Windows Known Folders API fails

#### 3. Immutability

The `AppDirs` instance is immutable after construction:

```pony
let _home: (String | None)
let _app_name: String
let _env: Map[String, String] val
```

This prevents bugs from:
- Accidental mutation of state
- Thread-safety issues
- Inconsistent directory paths

## Why I Wrote It This Way

### 1. Compile-Time Platform Detection

Using `ifdef` instead of runtime checks:

```pony
fun windows(): Bool =>
  ifdef windows then
    true
  else
    false
  end
```

**Why**: Platform detection is a compile-time property. Runtime checks would:
- Add unnecessary overhead
- Allow impossible states (e.g., Windows code on Unix)
- Complicate testing

### 2. Explicit Error Handling

Requiring `?` on all directory methods:

```pony
let data_dir = dirs.user_data_dir()?
```

**Why**: Missing home directory or environment variables are real failures, not exceptional cases. Forcing callers to handle errors prevents:
- Silent failures
- Unexpected behavior
- Security issues (writing to wrong locations)

### 3. Tilde Expansion

Expanding `~` in environment variables:

```pony
fun _expand_user(path: String): String ? =>
  let home = _home as String
  if path(0)? == 126 then  // ASCII '~'
    home + path.substring(1)?
  else
    path
  end
```

**Why**: Users expect `XDG_DATA_HOME=~/data` to work. Without expansion:
- Paths would be treated literally
- Data would be written to wrong locations
- User expectations violated

### 4. Path.join Over Path Concatenation

Using `Path.join` instead of string concatenation:

```pony
Path.join(base, _app_name)
```

**Why**: `Path.join` handles:
- Platform-specific separators
- Absolute vs relative paths
- Path normalization
- Edge cases (trailing slashes, etc.)

### 5. Recover Blocks for Immutable Collections

Using `recover val` for returning arrays:

```pony
fun site_data_dirs(): Array[String] val ? =>
  recover val
    let dirs = Array[String]
    // ... populate dirs
    dirs
  end
```

**Why**: This ensures:
- Returned arrays are immutable
- No capability violations
- Safe to share across actors

## Bug-Prevention Insights

### 1. Platform Detection

**Potential bugs**:
- Runtime platform checks could fail
- Impossible states (Windows code on Unix)

**Prevention**:
- Compile-time `ifdef` conditionals
- Platform enum with exhaustive matching

### 2. Environment Variable Handling

**Potential bugs**:
- Missing environment variables
- Malformed "KEY=VALUE" strings
- Inconsistent state

**Prevention**:
- Parse environment once at construction
- Use `try ... else` for optional variables
- Cache parsed values in immutable Map

### 3. Path Construction

**Potential bugs**:
- Wrong separators on different platforms
- Absolute/relative path confusion
- Path traversal vulnerabilities

**Prevention**:
- Use `Path.join` for all path construction
- Leverage stdlib path normalization
- Never manually concatenate paths

### 4. Tilde Expansion

**Potential bugs**:
- Literal `~` in paths
- Double expansion (`~~`)
- Missing home directory

**Prevention**:
- Explicit expansion with error handling
- Only expand at start of path
- Require home directory to be set

### 5. Windows Known Folders

**Potential bugs**:
- API call failures
- Memory leaks (CoTaskMemFree)
- Encoding issues (UTF-16 to UTF-8)

**Prevention**:
- Proper error handling for API calls
- Always free allocated memory
- Use WideCharToMultiByte for encoding conversion

## Potential Upstream Bugs

### 1. Tilde Expansion Edge Cases

The upstream uses:
```pony
(_home as String).join(path.split_by("~").values())
```

This could fail if:
- Path contains multiple `~` characters
- Home directory itself contains `~`
- Path is just `~` (should expand to home)

**Suggested fix**: Only expand `~` at the start of the path, not in the middle.

### 2. Version Suffix Duplication

The upstream applies version suffix in multiple places:
```pony
match \exhaustive\ _app_version
| None => os_specific_dir
| let v: String => Path.join(os_specific_dir, v)
end
```

But also in `user_state_dir`:
```pony
fun _unix_user_state_dir(): String ? =>
  Paths.join(
    [ _expand_user(...)?
      _app_name
      _Opt.get[String](_app_version, "")
    ])
```

This could lead to version being applied twice in some code paths.

### 3. Empty Author on Windows

The upstream uses:
```pony
_Opt.get[String](_app_author, "")
```

When author is None, this returns empty string, which could create paths like:
```
C:\Users\user\AppData\Local\\AppName
```

Notice the double separator. This might work on Windows but is not clean.

**Suggested fix**: Skip the author component entirely when it's None.

### 4. Site Data/Config on Windows

The upstream returns site data dirs on Windows, but the Python appdirs documentation warns:
```
WARNING: Do not use this on Windows. See the Vista-Fail note above for why.
```

The Pony implementation doesn't document this limitation.

### 5. Missing `osx_as_unix` Implementation

The upstream defines `_OsxAsUnix` platform but the implementation is incomplete. The test shows it should behave like Unix on macOS, but the code paths aren't fully implemented.

## Open Questions

1. **Why isn't `osx_as_unix` fully implemented?** The platform exists in the enum but the behavior isn't clearly defined.

2. **Should site dirs be supported on Windows?** The Python library warns against it, but the Pony implementation provides them.

3. **What's the correct behavior for `user_log_dir` on Windows?** The upstream returns `user_data_dir()`, but the Python library appends "Logs" with an `opinion` flag.

4. **How should we handle Windows Known Folders API failures?** The current implementation raises errors, but should there be fallbacks?

5. **Should we cache environment variable changes?** Currently, environment is read once at construction. Should there be a way to refresh?

## Conclusion

This reverse-engineered implementation captures the essential design of the upstream appdirs library while maintaining Pony's type safety and capability system. The key insights are:

1. **Platform-specific detection** should be compile-time, not runtime
2. **Environment variable handling** should be done once and cached
3. **Path construction** should use stdlib utilities, not manual concatenation
4. **Error handling** should be explicit and forced at the type level
5. **Immutability** prevents many classes of bugs

The implementation follows XDG specifications on Unix, macOS conventions, and provides a foundation for Windows Known Folders support.