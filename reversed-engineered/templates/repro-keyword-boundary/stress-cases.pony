use "templates"

actor Main
  new create(env: Env) =>
    // A: does 'ending' inside a loop act as the loop's END keyword?
    // If parsed as property: OK parse + renders '[x]' per item.
    // If hijacked: {{ end }} becomes orphan -> parse raises.
    try
      HTMLTemplate.parse("{{ for item in items }}[{{ ending }}]{{ end }}")?
      env.out.print("A loop+ending   -> parses (ending treated as PROPERTY)")
    else
      env.out.print("A loop+ending   -> PARSE ERROR ({{ ending }} closed the loop; {{ end }} orphaned => keyword hijack)")
    end

    // control: same shape with a normal property name
    try
      HTMLTemplate.parse("{{ for item in items }}[{{ name }}]{{ end }}")?
      env.out.print("A control name  -> parses")
    else
      env.out.print("A control name  -> PARSE ERROR")
    end

    // B: blocklist
    try
      HTMLTemplate.parse("X {{ blocklist }} Y")?
      env.out.print("B blocklist     -> parses")
    else
      env.out.print("B blocklist     -> PARSE ERROR")
    end

    // C: elsewhere
    try
      HTMLTemplate.parse("See {{ elsewhere }}")?
      env.out.print("C elsewhere     -> parses")
    else
      env.out.print("C elsewhere     -> PARSE ERROR")
    end

    // D: negative control — real if still works
    try
      let tD = HTMLTemplate.parse("{{ if show }}yes{{ end }}")?
      let vD = TemplateValues
      vD.update("show", "1")
      env.out.print("D real if       -> '" + tD.render(vD)? + "'")
    else
      env.out.print("D real if       -> PARSE/RUN ERROR")
    end
