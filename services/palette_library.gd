extends RefCounted

const PRESETS := {
	"4 色灰阶": ["181818", "626262", "ababab", "f5f5f5"],
	"PICO-8": ["000000", "1d2b53", "7e2553", "008751", "ab5236", "5f574f", "c2c3c7", "fff1e8",
		"ff004d", "ffa300", "ffec27", "00e436", "29adff", "83769c", "ff77a8", "ffccaa"],
	"DawnBringer 16": ["140c1c", "442434", "30346d", "4e4a4e", "854c30", "346524", "d04648", "757161",
		"597dce", "d27d2c", "8595a1", "6daa2c", "d2aa99", "6dc2ca", "dad45e", "deeed6"],
	"Sweetie 16": ["1a1c2c", "5d275d", "b13e53", "ef7d57", "ffcd75", "a7f070", "38b764", "257179",
		"29366f", "3b5dc9", "41a6f6", "73eff7", "f4f4f4", "94b0c2", "566c86", "333c57"],
	"DawnBringer 32": ["000000", "222034", "45283c", "663931", "8f563b", "df7126", "d9a066", "eec39a",
		"fbf236", "99e550", "6abe30", "37946e", "4b692f", "524b24", "323c39", "3f3f74",
		"306082", "5b6ee1", "639bff", "5fcde4", "cbdbfc", "ffffff", "9badb7", "847e87",
		"696a6a", "595652", "76428a", "ac3232", "d95763", "d77bba", "8f974a", "8a6f30"],
	"Oil 6": ["fbf5ef", "f2d3ab", "c69fa5", "8b6d9c", "494d7e", "272744"],
	"SLSO8": ["0d2b45", "203c56", "544e68", "8d697a", "d08159", "ffaa5e", "ffd4a3", "ffecd6"],
	"AAP-16": ["070708", "332222", "774433", "cc8855", "993311", "dd7711", "ffdd55", "ffff33",
		"55aa44", "115522", "44eebb", "3388dd", "5544aa", "555577", "aabbbb", "ffffff"],
	"Zughy 32": ["472d3c", "5e3643", "7a444a", "a05b53", "bf7958", "eea160", "f4cca1", "b6d53c",
		"71aa34", "397b44", "3c5956", "302c2e", "5a5353", "7d7071", "a0938e", "cfc6b8",
		"dff6f5", "8aebf1", "28ccdf", "3978a8", "394778", "39314b", "564064", "8e478c",
		"cd6093", "ffaeb6", "f4b41b", "f47e1b", "e6482e", "a93b3b", "827094", "4f546b"],
	"Apollo": ["172038", "253a5e", "3c5e8b", "4f8fba", "73bed3", "a4dddb", "19332d", "25562e",
		"468232", "75a743", "a8ca58", "d0da91", "4d2b32", "7a4841", "ad7757", "c09473",
		"d7b594", "e7d5b3", "341c27", "602c2c", "884b2b", "be772b", "de9e41", "e8c170",
		"241527", "411d31", "752438", "a53030", "cf573c", "da863e", "1e1d39", "402751",
		"7a367b", "a23e8c", "c65197", "df84a5", "090a14", "10141f", "151d28", "202e37",
		"394a50", "577277", "819796", "a8b5b2", "c7cfcc", "ebede9"],
	"Resurrect 64": ["2e222f", "3e3546", "625565", "966c6c", "ab947a", "694f62", "7f708a", "9babb2",
		"c7dcd0", "ffffff", "6e2727", "b33831", "ea4f36", "f57d4a", "ae2334", "e83b3b",
		"fb6b1d", "f79617", "f9c22b", "7a3045", "9e4539", "cd683d", "e6904e", "fbb954",
		"4c3e24", "676633", "a2a947", "d5e04b", "fbff86", "165a4c", "239063", "1ebc73",
		"91db69", "cddf6c", "313638", "374e4a", "547e64", "92a984", "b2ba90", "0b5e65",
		"0b8a8f", "0eaf9b", "30e1b9", "8ff8e2", "323353", "484a77", "4d65b4", "4d9be6",
		"8fd3ff", "45293f", "6b3e75", "905ea9", "a884f3", "eaaded", "753c54", "a24b6f",
		"cf657f", "ed8099", "831c5d", "c32454", "f04f78", "f68181", "fca790", "fdcbb0"],
	"基础 RGB / CMY": ["000000", "ffffff", "808080", "ff0000", "00ff00", "0000ff", "00ffff", "ff00ff",
		"ffff00"],
	"绘画灰阶": ["000000", "191919", "333333", "4d4d4d", "666666", "808080", "999999", "b3b3b3",
		"cccccc", "e6e6e6", "ffffff"],
	"肤色与暗部": ["fae3d6", "f2c9b4", "de9f7a", "c47957", "a65e43", "87442e", "673624", "48281d",
		"331e18", "5d4455", "776084"],
	"冷暖中性色": ["fff8ec", "e8d8c2", "c9b499", "a58a6c", "80674e", "544235", "332922", "f1f3f6",
		"d2d8e1", "aab5c4", "7f90a6", "56687f", "364656", "202c3b"],
	"水彩淡彩": ["f7eee1", "f7c4d2", "f2a7ab", "f7cea1", "f9dfa1", "e7e7a8", "cae2ad", "a7d8b7",
		"a3dadb", "a6cce7", "b7c0e9", "d4b8e9", "e6b4d9"],
}

const SECTION := "palettes"
const KEY := "custom"
const FILENAME := "palettes.cfg"

static func hex(color: Color) -> String:
	return color.to_html(color.a < 1.0)

static func load_custom(directory: String) -> Dictionary:
	var file := ConfigFile.new()
	var result := {}
	if file.load(directory.path_join(FILENAME)) != OK: return result
	var entries: Variant = file.get_value(SECTION, KEY, {})
	if not entries is Dictionary: return result
	for name in entries:
		if not name is String or name.is_empty(): continue
		var colors: Variant = entries[name]
		if not colors is Array or colors.is_empty(): continue
		var valid := true
		for color in colors:
			if not color is String or not color.length() in [6, 8] or not color.is_valid_hex_number(false):
				valid = false
				break
		if valid: result[name] = colors
	return result

static func save_custom(directory: String, palettes: Dictionary) -> Error:
	var file := ConfigFile.new()
	file.set_value(SECTION, KEY, palettes)
	return file.save(directory.path_join(FILENAME))
