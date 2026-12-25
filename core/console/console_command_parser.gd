## Parses console command lines with double quotes, semicolon chaining, and // comments.
class_name ConsoleCommandParser
extends RefCounted


## Parses [param input] into an ordered list of tokenized commands.
## Supports double-quoted arguments with \" and \\ escapes, ';' command chaining
## outside quotes, newline separation, and '//' line comments outside quotes.
static func parse_line(input: String) -> Array[PackedStringArray]:
	var commands: Array[PackedStringArray] = []
	var current_tokens: PackedStringArray = PackedStringArray()
	var current_token: String = ""
	var has_token: bool = false
	var in_quotes: bool = false
	var length: int = input.length()
	var idx: int = 0

	while idx < length:
		var ch: String = input[idx]

		if in_quotes:
			if ch == "\\" and idx + 1 < length:
				var next_ch: String = input[idx + 1]
				if next_ch == '"' or next_ch == "\\":
					current_token += next_ch
					idx += 2
					continue
			if ch == '"':
				in_quotes = false
				idx += 1
				continue
			current_token += ch
			idx += 1
			continue

		if ch == "\n" or ch == "\r":
			if has_token:
				current_tokens.append(current_token)
				current_token = ""
				has_token = false
			if not current_tokens.is_empty():
				commands.append(current_tokens)
				current_tokens = PackedStringArray()
			idx += 1
			continue

		if ch == "/" and idx + 1 < length and input[idx + 1] == "/" and not has_token:
			while idx < length and input[idx] != "\n" and input[idx] != "\r":
				idx += 1
			continue

		if ch == ";":
			if has_token:
				current_tokens.append(current_token)
				current_token = ""
				has_token = false
			if not current_tokens.is_empty():
				commands.append(current_tokens)
				current_tokens = PackedStringArray()
			idx += 1
			continue

		if ch == " " or ch == "\t":
			if has_token:
				current_tokens.append(current_token)
				current_token = ""
				has_token = false
			idx += 1
			continue

		if ch == '"':
			in_quotes = true
			has_token = true
			idx += 1
			continue

		current_token += ch
		has_token = true
		idx += 1

	if has_token:
		current_tokens.append(current_token)
	if not current_tokens.is_empty():
		commands.append(current_tokens)

	return commands
