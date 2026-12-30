# Texts beside private names, and one in a private block (text_form.sl).
import ../../../stdlib/stdlib.sl
import text_def.sl

[*] -> [* | str]
word __name "ada" end

page hello()
<p title="it's @1 \o/">{__name puts} @2 {"}" puts '}' drop}@3</p> # not a comment
{# a comment }
}<b>{{x}}</b> { } {}
  {1 if}<i>@4</i>{end}
 end
end

private
    page inner()  # (its own column
        "@5"
    end

    [*] -> [*]
    word __deep "deep" puts end
end

[*] -> [*]
word both hello inner __deep end
