class_name JoinCode
## The short code a host shows, and the link in its QR picture.
##
## Phones on one Wi-Fi share the first half of their address, so the code only carries the second half,
## plus which port and a secret. That finds the host without broadcasting, which many routers block.
## 6 characters = 30 bits: 16 address, 2 port, 12 secret.

const ALPHABET := "0123456789ABCDEFGHJKMNPQRSTVWXYZ" ## no I, L, O, U
const LENGTH := 6
const FIRST_PORT := 47624
const PORTS := 4
const SECRETS := 1 << 12
const LINK_START := "gyrogolf://join?"
const MAX_LINK := 200


static func encode(address: String, port: int, secret: int) -> String:
	var parts := address.split(".")
	var bits := (parts[2].to_int() << 22) | (parts[3].to_int() << 14) | ((port - FIRST_PORT) << 12) | secret
	var code := ""
	for i in LENGTH:
		code = ALPHABET[bits & 31] + code
		bits >>= 5
	return code


static func link(code: String, addresses: PackedStringArray) -> String:
	return "%scode=%s&host=%s" % [LINK_START, code, ",".join(addresses.slice(0, 3))]


## Reads what a player typed or scanned: {code, port, secret, addresses to try}, or {} if it is neither.
## Only private addresses come out, so a hostile link can't point the phone at the internet.
static func read(text: String, own_addresses: PackedStringArray) -> Dictionary:
	text = text.strip_edges()
	if text.length() > MAX_LINK:
		return {}
	var hosts := PackedStringArray()
	if text.begins_with(LINK_START):
		var code := ""
		for pair in text.trim_prefix(LINK_START).split("&"):
			if pair.begins_with("code="):
				code = pair.trim_prefix("code=")
			elif pair.begins_with("host="):
				hosts = pair.trim_prefix("host=").split(",")
		text = code
	text = text.to_upper().replace(" ", "").replace("-", "").replace("O", "0").replace("I", "1").replace("L", "1")
	if text.length() != LENGTH:
		return {}
	var bits := 0
	for c in text:
		var v := ALPHABET.find(c)
		if v < 0:
			return {}
		bits = (bits << 5) | v
	var addresses := PackedStringArray()
	for h in hosts.slice(0, 3):
		if is_private(h):
			addresses.append(h)
	for own in own_addresses:
		var parts := own.split(".")
		var guess := "%s.%s.%d.%d" % [parts[0], parts[1], (bits >> 22) & 255, (bits >> 14) & 255]
		if is_private(guess) and not guess in addresses:
			addresses.append(guess)
	return { code = text, port = FIRST_PORT + ((bits >> 12) & 3), secret = bits & (SECRETS - 1), addresses = addresses }


static func is_private(address: String) -> bool:
	var parts := address.split(".")
	if parts.size() != 4 or not address.is_valid_ip_address():
		return false
	var a := parts[0].to_int()
	var b := parts[1].to_int()
	return a == 10 or a == 127 or (a == 172 and b >= 16 and b < 32) or (a == 192 and b == 168) or (a == 169 and b == 254)


## This phone's Wi-Fi and hotspot addresses, best first. A running hotspot wins: it was turned on to
## play. Mobile data and VPNs are left out because other phones can't reach them.
static func local_addresses() -> PackedStringArray:
	var ranked := []
	for i: Dictionary in IP.get_local_interfaces():
		var n: String = i.name
		var rank := -1
		if n.begins_with("ap") or n.begins_with("swlan") or n.begins_with("softap") or n == "wlan1" or n == "wlan2":
			rank = 0
		elif n.begins_with("wl"):
			rank = 1
		elif n.begins_with("eth") or n.begins_with("en"):
			rank = 2
		elif n == "lo" and not OS.has_feature("android"):
			rank = 3 # several copies on one computer, for tests
		if rank < 0:
			continue
		for address: String in i.addresses:
			if is_private(address):
				ranked.append([rank, address])
	ranked.sort()
	var out := PackedStringArray()
	for r: Array in ranked:
		out.append(r[1])
	return out
