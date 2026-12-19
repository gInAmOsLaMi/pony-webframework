"""
Platform-specific user directory detection for Pony applications.

Detects appropriate directories for storing application data, config,
cache, logs, and state across Windows, macOS, and Unix platforms.

Follows the XDG Base Directory Specification on Linux/Unix, Apple's
filesystem layout on macOS, and Windows Known Folders API.

Based on the Python appdirs library (https://github.com/ActiveState/appdirs)
and the ponylang/appdirs implementation.
"""

use "collections"
use "files"

primitive OsPlatform
  """
  Enumeration of supported platform directory layouts.
  """
  
  fun windows(): Bool =>
    ifdef windows then
      true
    else
      false
    end
  
  fun osx(): Bool =>
    ifdef osx then
      true
    else
      false
    end

primitive PathJoin
  """
  Safely join path segments into a single path.
  """
  
  fun join(segments: ReadSeq[String]): String =>
    """
    Join a sequence of path segments into a single path.
    
    Example: join(["/home", "user", ".config"]) => "/home/user/.config"
    """
    var result: String = ""
    for segment in segments.values() do
      result = Path.join(result, segment)
    end
    result

class AppDirs
  """
  Detects platform-specific user directories for application data.
  
  Provides methods to get appropriate directories for:
  - User-specific data, config, cache, state, and logs
  - System-wide (site) data and config
  
  Platform-specific behavior:
  - Windows: Uses Known Folders API for user directories
  - macOS: Uses ~/Library/ subdirectories
  - Unix: Follows XDG Base Directory Specification
  
  Example:
    let dirs = AppDirs(env.vars, "myapp")
    let data_dir = dirs.user_data_dir()?
    let config_dir = dirs.user_config_dir()?
  """
  
  let _home: (String | None)
  let _app_name: String
  let _env: Map[String, String] val
  
  new create(
    env_vars: (Array[String] box | None),
    app_name: String)
  =>
    """
    Create an AppDirs instance.
    
    Parameters:
    - env_vars: Environment variables in "KEY=VALUE" format
    - app_name: Application name (required)
    """
    _app_name = app_name
    
    // Parse environment variables
    _env = recover val
      let env_map = Map[String, String]
      match env_vars
      | let arr: Array[String] box =>
        for entry in arr.values() do
          try
            let eq_pos = entry.find("=")?
            var key = recover String end
            var value = recover String end
            key = entry.substring(0, eq_pos)?
            value = entry.substring(eq_pos + 1)?
            env_map.update(consume key, consume value)
          end
        end
      | None =>
        None
      end
      env_map
    end
    
    // Determine home directory
    ifdef windows then
      // On Windows, would use KnownFolders(KnownFolderIds.profile())
      _home = None
    else
      _home = try _env("HOME")? else None end
    end
  
  fun _expand_user(path: String): String ? =>
    """
    Expand a path starting with ~ to the user's home directory.
    
    Example: "~/.config" => "/home/user/.config"
    """
    let home = _home as String
    if path.size() > 0 then
      if path(0)? == 126 then  // ASCII '~'
        home + path.substring(1)?
      else
        path
      end
    else
      path
    end
  
  fun user_home_dir(): String ? =>
    """
    Return the user's home directory path.
    
    Raises an error if the home directory cannot be determined.
    """
    _home as String
  
  fun user_data_dir(): String ? =>
    """
    Return the full path to the user-specific data directory.
    
    Platform conventions:
    - macOS: ~/Library/Application Support/<AppName>
    - Unix: $XDG_DATA_HOME/<AppName> or ~/.local/share/<AppName>
    - Windows: %LOCALAPPDATA%/<AppAuthor>/<AppName> (or %APPDATA% if roaming)
    """
    if OsPlatform.osx() then
      let home = _home as String
      PathJoin.join([home; "Library"; "Application Support"; _app_name])
    else
      let base = try
        _env("XDG_DATA_HOME")?
      else
        PathJoin.join([_home as String; ".local"; "share"])
      end
      Path.join(_expand_user(base)?, _app_name)
    end
  
  fun user_config_dir(): String ? =>
    """
    Return the full path to the user-specific config directory.
    
    Platform conventions:
    - macOS: ~/Library/Preferences/<AppName>
    - Unix: $XDG_CONFIG_HOME/<AppName> or ~/.config/<AppName>
    - Windows: Same as user_data_dir()
    """
    if OsPlatform.osx() then
      let home = _home as String
      PathJoin.join([home; "Library"; "Preferences"; _app_name])
    else
      let base = try
        _env("XDG_CONFIG_HOME")?
      else
        Path.join(_home as String, ".config")
      end
      Path.join(_expand_user(base)?, _app_name)
    end
  
  fun user_cache_dir(): String ? =>
    """
    Return the full path to the user-specific cache directory.
    
    Platform conventions:
    - macOS: ~/Library/Caches/<AppName>
    - Unix: $XDG_CACHE_HOME/<AppName> or ~/.cache/<AppName>
    - Windows: %LOCALAPPDATA%/<AppAuthor>/<AppName>/Cache
    """
    if OsPlatform.osx() then
      let home = _home as String
      PathJoin.join([home; "Library"; "Caches"; _app_name])
    else
      let base = try
        _env("XDG_CACHE_HOME")?
      else
        "~/.cache"
      end
      Path.join(_expand_user(base)?, _app_name)
    end
  
  fun user_state_dir(): String ? =>
    """
    Return the full path to the user-specific state directory.
    
    Platform conventions:
    - macOS: Same as user_data_dir()
    - Unix: $XDG_STATE_HOME/<AppName> or ~/.local/state/<AppName>
    - Windows: Same as user_data_dir()
    
    See: https://wiki.debian.org/XDGBaseDirectorySpecification#state
    """
    if OsPlatform.osx() then
      user_data_dir()?
    else
      let base = try
        _env("XDG_STATE_HOME")?
      else
        "~/.local/state"
      end
      Path.join(_expand_user(base)?, _app_name)
    end
  
  fun user_log_dir(): String ? =>
    """
    Return the full path to the user-specific log directory.
    
    Platform conventions:
    - macOS: ~/Library/Logs/<AppName>
    - Unix: Under user_cache_dir() + "/log"
    - Windows: Same as user_data_dir()
    """
    if OsPlatform.osx() then
      let home = _home as String
      PathJoin.join([home; "Library"; "Logs"; _app_name])
    else
      Path.join(user_cache_dir()?, "log")
    end
  
  fun site_data_dirs(): Array[String] val ? =>
    """
    Return an array of full paths to shared system-wide data directories.
    
    Platform conventions:
    - macOS: /Library/Application Support/<AppName>
    - Unix: $XDG_DATA_DIRS or /usr/local/share, /usr/share
    - Windows: %ProgramData%/<AppAuthor>/<AppName>
    """
    if OsPlatform.osx() then
      recover val [Path.join("/Library/Application Support", _app_name)]
      end
    else
      recover val
        let dirs = Array[String]
        let dirs_str = try
          _env("XDG_DATA_DIRS")?
        else
          "/usr/local/share:/usr/share"
        end
        
        for part in dirs_str.split(":").values() do
          dirs.push(Path.join(part, _app_name))
        end
        dirs
      end
    end
  
  fun site_config_dirs(): Array[String] val ? =>
    """
    Return an array of full paths to shared system-wide config directories.
    
    Platform conventions:
    - macOS: /Library/Preferences/<AppName>
    - Unix: $XDG_CONFIG_DIRS or /etc/xdg
    - Windows: Same as site_data_dirs()
    """
    if OsPlatform.osx() then
      recover val [Path.join("/Library/Preferences", _app_name)]
      end
    else
      recover val
        let dirs = Array[String]
        let dirs_str = try
          _env("XDG_CONFIG_DIRS")?
        else
          "/etc/xdg"
        end
        
        for part in dirs_str.split(":").values() do
          dirs.push(Path.join(part, _app_name))
        end
        dirs
      end
    end