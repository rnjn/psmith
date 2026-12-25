def dim: "\u001b[2m" + . + "\u001b[0m";
def bold: "\u001b[1m" + . + "\u001b[0m";
def short: tostring | gsub("\n"; " ") | if length > 160 then .[0:160] + "…" else . end;

def summary:
  .input as $i
  | if ($i | type) != "object" then ($i | short)
    elif $i.command then $i.command
    elif $i.file_path then $i.file_path
    elif $i.pattern then $i.pattern
    elif $i.url then $i.url
    elif $i.description then $i.description
    elif $i.prompt then $i.prompt
    else ($i | tostring) end
  | short;

def result_text:
  if type == "array" then map(.text? // "") | join("\n")
  elif type == "string" then .
  else tostring end;

def render:
  if .type == "assistant" then
    .message.content[]?
    | if .type == "text" then "\n" + .text
      elif .type == "tool_use" then "\n" + ("● " + .name | bold) + "(" + summary + ")"
      else empty end
  elif .type == "user" then
    .message.content[]?
    | select(type == "object" and .type == "tool_result")
    | (.content | result_text | split("\n")) as $l
    | (("  ⎿ " + ($l[0:4] | join("\n    ")))
       + (if ($l | length) > 4 then "\n    … +\(($l | length) - 4) lines" else "" end)) | dim
  elif .type == "result" then
    "\n" + ("── \(.subtype // "done") after \(((.duration_ms // 0) / 1000) | floor)s, cost $\((.total_cost_usd // 0) * 100 | round / 100)" | dim)
  else empty end;

. as $raw | (try fromjson catch null) as $e
| if $e == null then $raw else ($e | render) end
