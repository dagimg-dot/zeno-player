const std = @import("std");

const names = std.StaticStringMapWithEql([]const u8, std.ascii.eqlIgnoreCase).initComptime(.{
    .{ "am", "Amharic" },     .{ "amh", "Amharic" },    .{ "ar", "Arabic" },      .{ "ara", "Arabic" },
    .{ "bg", "Bulgarian" },   .{ "bul", "Bulgarian" },  .{ "bn", "Bengali" },     .{ "ben", "Bengali" },
    .{ "ca", "Catalan" },     .{ "cat", "Catalan" },    .{ "cs", "Czech" },       .{ "ces", "Czech" },
    .{ "cze", "Czech" },      .{ "da", "Danish" },      .{ "dan", "Danish" },     .{ "de", "German" },
    .{ "deu", "German" },     .{ "ger", "German" },     .{ "el", "Greek" },       .{ "ell", "Greek" },
    .{ "gre", "Greek" },      .{ "en", "English" },     .{ "eng", "English" },    .{ "es", "Spanish" },
    .{ "spa", "Spanish" },    .{ "et", "Estonian" },    .{ "est", "Estonian" },   .{ "fa", "Persian" },
    .{ "fas", "Persian" },    .{ "per", "Persian" },    .{ "fi", "Finnish" },     .{ "fin", "Finnish" },
    .{ "fil", "Filipino" },   .{ "fr", "French" },      .{ "fra", "French" },     .{ "fre", "French" },
    .{ "he", "Hebrew" },      .{ "heb", "Hebrew" },     .{ "hi", "Hindi" },       .{ "hin", "Hindi" },
    .{ "hr", "Croatian" },    .{ "hrv", "Croatian" },   .{ "hu", "Hungarian" },   .{ "hun", "Hungarian" },
    .{ "id", "Indonesian" },  .{ "ind", "Indonesian" }, .{ "is", "Icelandic" },   .{ "isl", "Icelandic" },
    .{ "ice", "Icelandic" },  .{ "it", "Italian" },     .{ "ita", "Italian" },    .{ "ja", "Japanese" },
    .{ "jpn", "Japanese" },   .{ "ko", "Korean" },      .{ "kor", "Korean" },     .{ "lt", "Lithuanian" },
    .{ "lit", "Lithuanian" }, .{ "lv", "Latvian" },     .{ "lav", "Latvian" },    .{ "ml", "Malayalam" },
    .{ "mal", "Malayalam" },  .{ "ms", "Malay" },       .{ "msa", "Malay" },      .{ "may", "Malay" },
    .{ "nb", "Norwegian" },   .{ "nob", "Norwegian" },  .{ "no", "Norwegian" },   .{ "nor", "Norwegian" },
    .{ "nl", "Dutch" },       .{ "nld", "Dutch" },      .{ "dut", "Dutch" },      .{ "om", "Oromo" },
    .{ "orm", "Oromo" },      .{ "pl", "Polish" },      .{ "pol", "Polish" },     .{ "pt", "Portuguese" },
    .{ "por", "Portuguese" }, .{ "ro", "Romanian" },    .{ "ron", "Romanian" },   .{ "rum", "Romanian" },
    .{ "ru", "Russian" },     .{ "rus", "Russian" },    .{ "sk", "Slovak" },      .{ "slk", "Slovak" },
    .{ "slo", "Slovak" },     .{ "sl", "Slovenian" },   .{ "slv", "Slovenian" },  .{ "so", "Somali" },
    .{ "som", "Somali" },     .{ "sr", "Serbian" },     .{ "srp", "Serbian" },    .{ "sv", "Swedish" },
    .{ "swe", "Swedish" },    .{ "sw", "Swahili" },     .{ "swa", "Swahili" },    .{ "ta", "Tamil" },
    .{ "tam", "Tamil" },      .{ "te", "Telugu" },      .{ "tel", "Telugu" },     .{ "th", "Thai" },
    .{ "tha", "Thai" },       .{ "ti", "Tigrinya" },    .{ "tir", "Tigrinya" },   .{ "tr", "Turkish" },
    .{ "tur", "Turkish" },    .{ "uk", "Ukrainian" },   .{ "ukr", "Ukrainian" },  .{ "ur", "Urdu" },
    .{ "urd", "Urdu" },       .{ "vi", "Vietnamese" },  .{ "vie", "Vietnamese" }, .{ "zh", "Chinese" },
    .{ "zho", "Chinese" },    .{ "chi", "Chinese" },
});

pub fn name(code: []const u8) ?[]const u8 {
    const end = std.mem.indexOfAny(u8, code, "-_") orelse code.len;
    return names.get(code[0..end]);
}

/// The code comes out of media files and goes into mpv's options.
pub fn isCode(code: []const u8) bool {
    for (code) |ch| if (!std.ascii.isAlphanumeric(ch) and ch != '-') return false;
    return name(code) != null;
}

test "a code with more in it than a language is refused" {
    for ([_][]const u8{ "eng", "pt-BR", "am" }) |code| try std.testing.expect(isCode(code));
    for ([_][]const u8{ "", "und", "en-,sid=no", "en_US", "en-\n" }) |code| try std.testing.expect(!isCode(code));
}

test "two and three letter codes, either ISO 639-2 form, and regions" {
    try std.testing.expectEqualStrings("English", name("eng").?);
    try std.testing.expectEqualStrings("French", name("fre").?);
    try std.testing.expectEqualStrings("Portuguese", name("pt-BR").?);
    try std.testing.expectEqualStrings("Amharic", name("AMH").?);
    try std.testing.expectEqual(null, name("und"));
    try std.testing.expectEqual(null, name(""));
}
