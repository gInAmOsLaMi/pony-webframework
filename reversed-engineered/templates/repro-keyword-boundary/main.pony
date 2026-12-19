use "templates"

actor Main
  new create(env: Env) =>
    try
      let t1 = HTMLTemplate.parse("Hi {{ name }}!")?
      let v1 = TemplateValues
      v1.update("name", "Albert")
      env.out.print("[control]  Hi {{ name }} -> '" + t1.render(v1)? + "' (expect 'Hi Albert!')")
    else
      env.out.print("[control]  RAISED")
    end

    try
      let t2 = HTMLTemplate.parse("Hi {{ iffy }}!")?
      let v2 = TemplateValues
      v2.update("iffy", "world")
      env.out.print("[iffy]     Hi {{ iffy }} -> '" + t2.render(v2)? + "' (expect 'Hi world!')")
    else
      env.out.print("[iffy]     RAISED")
    end

    try
      let t3 = HTMLTemplate.parse("A {{ ending }} B")?
      let v3 = TemplateValues
      v3.update("ending", "X")
      env.out.print("[ending]   A {{ ending }} B -> '" + t3.render(v3)? + "' (expect 'A X B')")
    else
      env.out.print("[ending]   RAISED")
    end

    try
      let t4 = HTMLTemplate.parse("A {{ elsewhat }} B")?
      let v4 = TemplateValues
      v4.update("elsewhat", "X")
      env.out.print("[elsewhat] A {{ elsewhat }} B -> '" + t4.render(v4)? + "' (expect 'A X B')")
    else
      env.out.print("[elsewhat] RAISED")
    end

    try
      let t5 = HTMLTemplate.parse("{{ forsale }}")?
      let v5 = TemplateValues
      v5.update("forsale", "yes")
      env.out.print("[forsale]  {{ forsale }} -> '" + t5.render(v5)? + "' (expect 'yes')")
    else
      env.out.print("[forsale]  RAISED")
    end

    // the real killer: iffy-property followed by an unrelated end
    try
      let t6 = HTMLTemplate.parse("Hi {{ iffy }} there {{ end }}")?
      let v6 = TemplateValues
      v6.update("iffy", "world")
      env.out.print("[if+end]   'Hi {{ iffy }} there {{ end }}' -> '" + t6.render(v6)? + "' (property iffy consumed as IF keyword: renders '" + t6.render(v6)? + "' regardless of iffy's value)")
    else
      env.out.print("[if+end]   RAISED")
    end
