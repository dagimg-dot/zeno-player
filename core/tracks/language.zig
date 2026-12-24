const std = @import("std");

const names = std.StaticStringMapWithEql([]const u8, std.ascii.eqlIgnoreCase).initComptime(.{
    .{ "am", "Amharic" },     .{ "amh", "Amharic" },     .{ "ar", "Arabic" },      .{ "ara", "Arabic" },
    .{ "bg", "Bulgarian" },   .{ "bul", "Bulgarian" },   .{ "bn", "Bengali" },     .{ "ben", "Bengali" },
    .{ "ca", "Catalan" },     .{ "cat", "Catalan" },     .{ "cs", "Czech" },       .{ "ces", "Czech" },
    .{ "cze", "Czech" },      .{ "da", "Danish" },       .{ "dan", "Danish" },     .{ "de", "German" },
    .{ "deu", "German" },     .{ "ger", "German" },      .{ "el", "Greek" },       .{ "ell", "Greek" },
    .{ "gre", "Greek" },      .{ "en", "English" },      .{ "eng", "English" },    .{ "es", "Spanish" },
    .{ "spa", "Spanish" },    .{ "et", "Estonian" },     .{ "est", "Estonian" },   .{ "fa", "Persian" },
    .{ "fas", "Persian" },    .{ "per", "Persian" },     .{ "fi", "Finnish" },     .{ "fin", "Finnish" },
    .{ "fil", "Filipino" },   .{ "fr", "French" },       .{ "fra", "French" },     .{ "fre", "French" },
    .{ "he", "Hebrew" },      .{ "heb", "Hebrew" },      .{ "hi", "Hindi" },       .{ "hin", "Hindi" },
    .{ "hr", "Croatian" },    .{ "hrv", "Croatian" },    .{ "hu", "Hungarian" },   .{ "hun", "Hungarian" },
    .{ "id", "Indonesian" },  .{ "ind", "Indonesian" },  .{ "is", "Icelandic" },   .{ "isl", "Icelandic" },
    .{ "ice", "Icelandic" },  .{ "it", "Italian" },      .{ "ita", "Italian" },    .{ "ja", "Japanese" },
    .{ "jpn", "Japanese" },   .{ "ko", "Korean" },       .{ "kor", "Korean" },     .{ "lt", "Lithuanian" },
    .{ "lit", "Lithuanian" }, .{ "lv", "Latvian" },      .{ "lav", "Latvian" },    .{ "ml", "Malayalam" },
    .{ "mal", "Malayalam" },  .{ "ms", "Malay" },        .{ "msa", "Malay" },      .{ "may", "Malay" },
    .{ "nb", "Norwegian" },   .{ "nob", "Norwegian" },   .{ "no", "Norwegian" },   .{ "nor", "Norwegian" },
    .{ "nl", "Dutch" },       .{ "nld", "Dutch" },       .{ "dut", "Dutch" },      .{ "om", "Oromo" },
    .{ "orm", "Oromo" },      .{ "pl", "Polish" },       .{ "pol", "Polish" },     .{ "pt", "Portuguese" },
    .{ "por", "Portuguese" }, .{ "ro", "Romanian" },     .{ "ron", "Romanian" },   .{ "rum", "Romanian" },
    .{ "ru", "Russian" },     .{ "rus", "Russian" },     .{ "sk", "Slovak" },      .{ "slk", "Slovak" },
    .{ "slo", "Slovak" },     .{ "sl", "Slovenian" },    .{ "slv", "Slovenian" },  .{ "so", "Somali" },
    .{ "som", "Somali" },     .{ "sr", "Serbian" },      .{ "srp", "Serbian" },    .{ "sv", "Swedish" },
    .{ "swe", "Swedish" },    .{ "sw", "Swahili" },      .{ "swa", "Swahili" },    .{ "ta", "Tamil" },
    .{ "tam", "Tamil" },      .{ "te", "Telugu" },       .{ "tel", "Telugu" },     .{ "th", "Thai" },
    .{ "tha", "Thai" },       .{ "ti", "Tigrinya" },     .{ "tir", "Tigrinya" },   .{ "tr", "Turkish" },
    .{ "tur", "Turkish" },    .{ "uk", "Ukrainian" },    .{ "ukr", "Ukrainian" },  .{ "ur", "Urdu" },
    .{ "urd", "Urdu" },       .{ "vi", "Vietnamese" },   .{ "vie", "Vietnamese" }, .{ "zh", "Chinese" },
    .{ "zho", "Chinese" },    .{ "chi", "Chinese" },     .{ "af", "Afrikaans" },   .{ "afr", "Afrikaans" },
    .{ "az", "Azerbaijani" }, .{ "aze", "Azerbaijani" }, .{ "be", "Belarusian" },  .{ "bel", "Belarusian" },
    .{ "bs", "Bosnian" },     .{ "bos", "Bosnian" },     .{ "cy", "Welsh" },       .{ "cym", "Welsh" },
    .{ "wel", "Welsh" },      .{ "eu", "Basque" },       .{ "eus", "Basque" },     .{ "baq", "Basque" },
    .{ "ga", "Irish" },       .{ "gle", "Irish" },       .{ "gl", "Galician" },    .{ "glg", "Galician" },
    .{ "gu", "Gujarati" },    .{ "guj", "Gujarati" },    .{ "ha", "Hausa" },       .{ "hau", "Hausa" },
    .{ "hy", "Armenian" },    .{ "hye", "Armenian" },    .{ "arm", "Armenian" },   .{ "ig", "Igbo" },
    .{ "ibo", "Igbo" },       .{ "ka", "Georgian" },     .{ "kat", "Georgian" },   .{ "geo", "Georgian" },
    .{ "kk", "Kazakh" },      .{ "kaz", "Kazakh" },      .{ "km", "Khmer" },       .{ "khm", "Khmer" },
    .{ "kn", "Kannada" },     .{ "kan", "Kannada" },     .{ "ku", "Kurdish" },     .{ "kur", "Kurdish" },
    .{ "la", "Latin" },       .{ "lat", "Latin" },       .{ "lo", "Lao" },         .{ "lao", "Lao" },
    .{ "mk", "Macedonian" },  .{ "mkd", "Macedonian" },  .{ "mac", "Macedonian" }, .{ "mn", "Mongolian" },
    .{ "mon", "Mongolian" },  .{ "mr", "Marathi" },      .{ "mar", "Marathi" },    .{ "my", "Burmese" },
    .{ "mya", "Burmese" },    .{ "bur", "Burmese" },     .{ "ne", "Nepali" },      .{ "nep", "Nepali" },
    .{ "nn", "Norwegian" },   .{ "nno", "Norwegian" },   .{ "pa", "Punjabi" },     .{ "pan", "Punjabi" },
    .{ "ps", "Pashto" },      .{ "pus", "Pashto" },      .{ "si", "Sinhala" },     .{ "sin", "Sinhala" },
    .{ "sq", "Albanian" },    .{ "sqi", "Albanian" },    .{ "alb", "Albanian" },   .{ "tl", "Tagalog" },
    .{ "tgl", "Tagalog" },    .{ "uz", "Uzbek" },        .{ "uzb", "Uzbek" },      .{ "yo", "Yoruba" },
    .{ "yor", "Yoruba" },     .{ "zu", "Zulu" },         .{ "zul", "Zulu" },
});

pub fn name(code: []const u8) ?[]const u8 {
    const end = std.mem.indexOfAny(u8, code, "-_") orelse code.len;
    return names.get(code[0..end]);
}

/// Whether two codes mean one language, as "fre", "fra" and "fr-CA" do.
pub fn same(a: []const u8, b: []const u8) bool {
    const known = name(a) orelse return std.ascii.eqlIgnoreCase(a, b);
    return std.mem.eql(u8, known, name(b) orelse return false);
}

/// Whether it names a language, one known here by name or not. It comes out
/// of media files and goes into mpv's options.
pub fn isCode(code: []const u8) bool {
    for (code) |ch| if (!std.ascii.isAlphanumeric(ch) and ch != '-') return false;
    const main = std.mem.sliceTo(code, '-');
    if (main.len < 2 or main.len > 3) return false;
    for (main) |ch| if (!std.ascii.isAlphabetic(ch)) return false;
    // Undetermined, several, none, and one without a code.
    for ([_][]const u8{ "und", "mul", "zxx", "mis" }) |none| if (std.ascii.eqlIgnoreCase(main, none)) return false;
    return true;
}

test "a code with more in it than a language is refused" {
    for ([_][]const u8{ "eng", "pt-BR", "am", "mar", "nah" }) |code| try std.testing.expect(isCode(code));
    for ([_][]const u8{ "", "und", "en-,sid=no", "en_US", "en-\n", "UND", "mul", "english", "e1" }) |code| try std.testing.expect(!isCode(code));
}

test "two and three letter codes, either ISO 639-2 form, and regions" {
    try std.testing.expectEqualStrings("English", name("eng").?);
    try std.testing.expectEqualStrings("French", name("fre").?);
    try std.testing.expectEqualStrings("Portuguese", name("pt-BR").?);
    try std.testing.expectEqualStrings("Amharic", name("AMH").?);
    try std.testing.expectEqualStrings("Georgian", name("geo").?);
    try std.testing.expectEqual(null, name("und"));
    try std.testing.expectEqual(null, name(""));
}
