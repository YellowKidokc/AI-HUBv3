; ============================================================
;  AI-HUB v3 - json.ahk
;  Minimal JSON parser / serializer for AutoHotkey v2.
;  Objects -> Map, arrays -> Array, null -> "".
;  NOTE: definitions only. This file must contain no top-level
;  statements (see main.ahk for why).
; ============================================================

JSON_Parse(text) {
    pos := 1
    value := _J_Value(text, &pos)
    return value
}

JSON_Stringify(value, indent := "") {
    return _J_Write(value, indent, "")
}

; ── parsing ────────────────────────────────────────────────
_J_Skip(text, &pos) {
    len := StrLen(text)
    while (pos <= len) {
        c := SubStr(text, pos, 1)
        if (c = " " || c = "`t" || c = "`n" || c = "`r")
            pos++
        else
            break
    }
}

_J_Value(text, &pos) {
    _J_Skip(text, &pos)
    c := SubStr(text, pos, 1)
    if (c = "{")
        return _J_Object(text, &pos)
    if (c = "[")
        return _J_Array(text, &pos)
    if (c = '"')
        return _J_String(text, &pos)
    if (SubStr(text, pos, 4) = "true") {
        pos += 4
        return true
    }
    if (SubStr(text, pos, 5) = "false") {
        pos += 5
        return false
    }
    if (SubStr(text, pos, 4) = "null") {
        pos += 4
        return ""
    }
    return _J_Number(text, &pos)
}

_J_Object(text, &pos) {
    obj := Map()
    pos++                                  ; consume {
    _J_Skip(text, &pos)
    if (SubStr(text, pos, 1) = "}") {
        pos++
        return obj
    }
    loop {
        _J_Skip(text, &pos)
        if (SubStr(text, pos, 1) != '"')
            throw Error("JSON: expected key at position " pos)
        key := _J_String(text, &pos)
        _J_Skip(text, &pos)
        if (SubStr(text, pos, 1) != ":")
            throw Error("JSON: expected ':' at position " pos)
        pos++
        obj[key] := _J_Value(text, &pos)
        _J_Skip(text, &pos)
        c := SubStr(text, pos, 1)
        pos++
        if (c = "}")
            return obj
        if (c != ",")
            throw Error("JSON: expected ',' or '}' at position " (pos - 1))
    }
}

_J_Array(text, &pos) {
    arr := []
    pos++                                  ; consume [
    _J_Skip(text, &pos)
    if (SubStr(text, pos, 1) = "]") {
        pos++
        return arr
    }
    loop {
        arr.Push(_J_Value(text, &pos))
        _J_Skip(text, &pos)
        c := SubStr(text, pos, 1)
        pos++
        if (c = "]")
            return arr
        if (c != ",")
            throw Error("JSON: expected ',' or ']' at position " (pos - 1))
    }
}

_J_String(text, &pos) {
    pos++                                  ; consume opening quote
    out := ""
    len := StrLen(text)
    while (pos <= len) {
        c := SubStr(text, pos, 1)
        if (c = '"') {
            pos++
            return out
        }
        if (c = "\") {
            e := SubStr(text, pos + 1, 1)
            pos += 2
            if (e = "n")
                out .= "`n"
            else if (e = "r")
                out .= "`r"
            else if (e = "t")
                out .= "`t"
            else if (e = "b")
                out .= Chr(8)
            else if (e = "f")
                out .= Chr(12)
            else if (e = "u") {
                out .= Chr("0x" SubStr(text, pos, 4))
                pos += 4
            } else
                out .= e                   ; \" \\ \/ and anything else
            continue
        }
        out .= c
        pos++
    }
    throw Error("JSON: unterminated string")
}

_J_Number(text, &pos) {
    start := pos
    len := StrLen(text)
    while (pos <= len) {
        c := SubStr(text, pos, 1)
        if (c = "-" || c = "+" || c = "." || c = "e" || c = "E" || (c >= "0" && c <= "9"))
            pos++
        else
            break
    }
    raw := SubStr(text, start, pos - start)
    if (raw = "")
        throw Error("JSON: unexpected character at position " start)
    return raw + 0
}

; ── serializing ────────────────────────────────────────────
_J_Write(value, indent, pad) {
    if (value is Map)
        return _J_WriteMap(value, indent, pad)
    if (value is Array)
        return _J_WriteArray(value, indent, pad)
    if (value is Number)
        return value ""
    if (IsObject(value))
        return _J_WriteMap(_J_ObjToMap(value), indent, pad)
    return '"' JSON_Escape(value "") '"'
}

_J_ObjToMap(obj) {
    m := Map()
    for k, v in obj.OwnProps()
        m[k] := v
    return m
}

_J_WriteMap(m, indent, pad) {
    if (m.Count = 0)
        return "{}"
    inner := pad indent
    nl := indent = "" ? "" : "`n"
    sep := indent = "" ? "," : ",`n" inner
    out := "{" nl inner
    first := true
    for k, v in m {
        if !first
            out .= sep
        out .= '"' JSON_Escape(k "") '":' (indent = "" ? "" : " ") _J_Write(v, indent, inner)
        first := false
    }
    return out . nl . (indent = "" ? "" : pad) . "}"
}

_J_WriteArray(arr, indent, pad) {
    if (arr.Length = 0)
        return "[]"
    inner := pad indent
    nl := indent = "" ? "" : "`n"
    sep := indent = "" ? "," : ",`n" inner
    out := "[" nl inner
    first := true
    for v in arr {
        if !first
            out .= sep
        out .= _J_Write(v, indent, inner)
        first := false
    }
    return out . nl . (indent = "" ? "" : pad) . "]"
}

JSON_Escape(str) {
    str := StrReplace(str, "\", "\\")
    str := StrReplace(str, '"', '\"')
    str := StrReplace(str, "`r", "\r")
    str := StrReplace(str, "`n", "\n")
    str := StrReplace(str, "`t", "\t")
    return str
}

; ── convenience getters (missing key -> default, never throws) ──
JSON_Get(obj, key, default := "") {
    try {
        if (obj is Map)
            return obj.Has(key) ? obj[key] : default
        if (IsObject(obj) && obj.HasOwnProp(key))
            return obj.%key%
    }
    return default
}

JSON_Str(obj, key, default := "") {
    v := JSON_Get(obj, key, default)
    return IsObject(v) ? default : v ""
}

JSON_Num(obj, key, default := 0) {
    v := JSON_Get(obj, key, default)
    return IsNumber(v) ? v + 0 : default
}
