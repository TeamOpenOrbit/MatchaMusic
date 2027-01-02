#!/usr/bin/env python3
"""Checks Resources/*.lproj against the texts the code asks for, and writes the Korean table.

	scripts/strings.py <build folder> <the app's Resources folder>

The keys are the Korean texts in the code, so nobody keeps a Korean table by hand. The app still needs
one: without it a Korean Mac is given the English.
"""
import json, pathlib, plistlib, re, subprocess, sys

build, app = map(pathlib.Path, sys.argv[1:])
resources = pathlib.Path(__file__).resolve().parent.parent / "Resources"
# %@, %lld, %1$@, %+.1f; and %%, which is a % and no placeholder
PLACEHOLDER = re.compile(r"%(?:(\d+)\$)?[-+#0]*\d*(?:\.\d+)?((?:hh|h|ll|l|q|z)?[@diouxXfFeEgGaAcsSp])|%%")
PLURALS = {"zero", "one", "two", "few", "many", "other"}


def read(path):
	if not path.exists():
		return {}
	return json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", path]))


def placeholders(text):
	found = [m for m in PLACEHOLDER.finditer(text) if m[2]]
	return {int(m[1] or n): m[2] for n, m in enumerate(found, 1)}


def fits(key, text, plural):
	wanted, got = placeholders(key), placeholders(text)
	# a text that is formatted takes a lone % for the start of a placeholder
	if PLACEHOLDER.search(key) and "%" in PLACEHOLDER.sub("", text):
		return False
	# "one song" may leave the number out
	return got.items() <= wanted.items() if plural else got == wanted


# the build only ever shows fits() a good table, so what it must refuse is tried on every run
assert not fits("%@ %lld", "%@", False), "a dropped placeholder"
assert not fits("%lld", "%@", False), "a changed type"
assert fits("%@ %lld", "%2$lld %1$@", False) and not fits("%@ %lld", "%1$lld %2$@", False), "reordered placeholders"
assert not fits("%@", "%@ 100%", False), "a lone % in a formatted text"
assert fits("%lld", "one song", True) and not fits("%lld", "one song", False), "a plural form without the number"


# one list for each source file, and the newest one: there is one per architecture, and another Xcode
# may have left its own behind
lists = {}
for file in sorted(build.rglob("*.stringsdata"), key=lambda file: file.stat().st_mtime):
	try:
		found = json.loads(file.read_bytes())
		source = pathlib.Path(found["source"]).resolve()
	# Xcode keeps other things under the same extension
	except (ValueError, KeyError, TypeError):
		continue
	# a file that has gone, or one that is not the app's
	if source.is_relative_to(resources.parent / "Sources") and source.exists():
		lists[source] = found
used = {entry["key"] for found in lists.values() for entry in found.get("tables", {}).get("Localizable", [])}
if not used:
	sys.exit(f"no texts found in {build}: delete it and build again")

errors = []
needed = read(resources / "en.lproj/InfoPlist.strings")
for lproj in sorted(resources.glob("*.lproj")):
	def error(what, key):
		errors.append(f"{lproj.name}: {what} {json.dumps(key, ensure_ascii=False)}")

	for key in needed.keys() - read(lproj / "InfoPlist.strings").keys():
		error("InfoPlist.strings lacks", key)
	if lproj.name == "ko.lproj":
		continue
	texts = read(lproj / "Localizable.strings")
	plurals = read(lproj / "Localizable.stringsdict")
	for key in sorted(used - texts.keys() - plurals.keys()):
		error("missing", key)
	for key in sorted((texts.keys() | plurals.keys()) - used):
		error("not used by the code", key)
	forms = [(key, text, False) for key, text in texts.items()] + [
		(key, text, True)
		for key, entry in plurals.items()
		for variable in entry.values() if isinstance(variable, dict)
		for form, text in variable.items() if form in PLURALS
	]
	for key, text, plural in forms:
		if key in used and not fits(key, text, plural):
			error(f"placeholders of {json.dumps(text, ensure_ascii=False)} differ from those of", key)
if errors:
	sys.exit("\n".join(errors))

with open(app / "ko.lproj/Localizable.strings", "wb") as table:
	plistlib.dump({key: key for key in used}, table)
