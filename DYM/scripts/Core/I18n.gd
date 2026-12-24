extends Node
## Centralised localisation (autoload "I18n"): English + Spanish.
##
##   I18n.t("settings.title")            -> "Settings" / "Ajustes"
##   I18n.t("game.pts", [1200])          -> "1200 pts"   (printf-style placeholders)
##
## Strings live ONLY in scripts/Core/Lang_en.gd and Lang_es.gd. English is the fallback for any
## missing key (and the key itself is returned if even English lacks it). The language is
## Settings.lang; a fresh install is English whatever the phone language is. Changing it rebuilds the
## visible screens immediately (Settings.VISUAL contains "lang"). Level names, song titles and
## artist names are user data and are never translated.

const LANG_NAMES := {"en": "English", "es": "Español"}

func t(key: String, args: Array = []) -> String:
    var table: Dictionary = LangEs.T if Settings.lang == "es" else LangEn.T
    var s: String = ""
    if table.has(key):
        s = table[key]
    elif LangEn.T.has(key):
        s = LangEn.T[key]
    else:
        return key
    if args.is_empty():
        return s
    return s % args
