class_name RealEvents
## The real 2027 men's tour calendar, from the schedule the PGA Tour published on 26 August 2026,
## with the course that hosts each event (the main one where there are several). Names are used only
## as facts: GyroGolf has no connection with any of these events, and shows none of their logos.
##
## Left out: the events that share a week with a bigger one (Myrtle Beach, ISCO, Corales Puntacana
## and one not yet named in February), and the Zurich Classic, which is played in teams.

const YEAR := 2027

enum Kind { REGULAR, SIGNATURE, MAJOR, PLAYOFF, FINAL }

const KIND_NAMES := { Kind.REGULAR: "", Kind.SIGNATURE: "Signature event", Kind.MAJOR: "Major", Kind.PLAYOFF: "Playoffs", Kind.FINAL: "Season final" }

## key, name, first day, last day, course id, kind, field, cut (and ties; 0 = none).
const _TABLE: Array[Array] = [
	["american-express", "The American Express", "2027-01-21", "2027-01-24", "r19223852", Kind.REGULAR, 156, 65],
	["sentry", "The Sentry", "2027-01-27", "2027-01-30", "r21909524", Kind.REGULAR, 144, 65],
	["pebble-beach", "AT&T Pebble Beach Pro-Am", "2027-02-04", "2027-02-07", "r3741806", Kind.SIGNATURE, 80, 0],
	["phoenix", "WM Phoenix Open", "2027-02-11", "2027-02-14", "w78388948", Kind.REGULAR, 120, 65],
	["genesis", "The Genesis Invitational", "2027-02-18", "2027-02-21", "w44652700", Kind.SIGNATURE, 72, 50],
	["cognizant", "Cognizant Classic", "2027-02-25", "2027-02-28", "w1483954804", Kind.REGULAR, 120, 65],
	["cadillac", "Cadillac Championship", "2027-03-04", "2027-03-07", "w112673308", Kind.SIGNATURE, 72, 0],
	["players", "The Players Championship", "2027-03-11", "2027-03-14", "r1783123", Kind.SIGNATURE, 120, 65],
	["arnold-palmer", "Arnold Palmer Invitational", "2027-03-18", "2027-03-21", "r5462405", Kind.SIGNATURE, 72, 50],
	["houston", "Texas Children's Houston Open", "2027-03-25", "2027-03-28", "r13729803", Kind.REGULAR, 120, 65],
	["texas", "Valero Texas Open", "2027-04-01", "2027-04-04", "w79659611", Kind.REGULAR, 132, 65],
	["masters", "Masters Tournament", "2027-04-08", "2027-04-11", "w871993734", Kind.MAJOR, 90, 50],
	["heritage", "RBC Heritage", "2027-04-15", "2027-04-18", "r4813858", Kind.SIGNATURE, 72, 0],
	["byron-nelson", "The CJ Cup Byron Nelson", "2027-04-29", "2027-05-02", "w448674021", Kind.REGULAR, 144, 65],
	["valspar", "Valspar Championship", "2027-05-06", "2027-05-09", "r5462778", Kind.REGULAR, 132, 65],
	["truist", "Truist Championship", "2027-05-13", "2027-05-16", "w877659537", Kind.SIGNATURE, 72, 0],
	["pga", "PGA Championship", "2027-05-20", "2027-05-23", "w910555574", Kind.MAJOR, 156, 70],
	["schwab", "Charles Schwab Challenge", "2027-05-27", "2027-05-30", "w27865544", Kind.REGULAR, 132, 65],
	["memorial", "Memorial Tournament", "2027-06-03", "2027-06-06", "r337418", Kind.SIGNATURE, 72, 50],
	["canadian-open", "RBC Canadian Open", "2027-06-10", "2027-06-13", "r17057039", Kind.REGULAR, 144, 65],
	["us-open", "U.S. Open", "2027-06-17", "2027-06-20", "r3741806", Kind.MAJOR, 156, 60],
	["travelers", "Travelers Championship", "2027-06-24", "2027-06-27", "r4091841", Kind.SIGNATURE, 72, 0],
	["john-deere", "John Deere Classic", "2027-07-01", "2027-07-04", "r12585470", Kind.REGULAR, 144, 65],
	["scottish-open", "Genesis Scottish Open", "2027-07-08", "2027-07-11", "w161230026", Kind.REGULAR, 156, 65],
	["open", "The Open Championship", "2027-07-15", "2027-07-18", "w1019045811", Kind.MAJOR, 156, 70],
	["3m", "3M Open", "2027-07-22", "2027-07-25", "r16135348", Kind.REGULAR, 144, 65],
	["sompo", "Sompo Championship", "2027-07-29", "2027-08-01", "w35828614", Kind.REGULAR, 144, 65],
	["raymond-james", "GO by Raymond James", "2027-08-05", "2027-08-08", "r22134823", Kind.REGULAR, 144, 65],
	["st-jude", "FedEx St. Jude Championship", "2027-08-12", "2027-08-15", "r4849522", Kind.PLAYOFF, 70, 0],
	["bmw", "BMW Championship", "2027-08-19", "2027-08-22", "r22181037", Kind.PLAYOFF, 50, 0],
	["tour-championship", "Tour Championship", "2027-08-26", "2027-08-29", "w25587469", Kind.FINAL, 30, 0],
]

## How much of the calendar a season has: name, and which kinds of event.
const SCOPES := {
	&"all": ["Every event", [Kind.REGULAR, Kind.SIGNATURE, Kind.MAJOR, Kind.PLAYOFF, Kind.FINAL]],
	&"big": ["The big events", [Kind.SIGNATURE, Kind.MAJOR, Kind.PLAYOFF, Kind.FINAL]],
	&"majors": ["The four majors", [Kind.MAJOR]],
}


## {key, name, first, last, course_id, kind, field, cut}
static func list(scope: StringName = &"all") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in _TABLE:
		if row[5] in SCOPES[scope][1]:
			out.append({ key = row[0], name = row[1], first = row[2], last = row[3], course_id = row[4], kind = row[5], field = row[6], cut = row[7] })
	return out


static func find(key: String) -> Dictionary:
	for e in list():
		if e.key == key:
			return e
	return {}


## "Apr 8-11", or "Jul 29-Aug 1".
static func dates(e: Dictionary) -> String:
	const MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	var a: PackedStringArray = e.first.split("-")
	var b: PackedStringArray = e.last.split("-")
	return "%s %d-%s%d" % [MONTHS[int(a[1]) - 1], int(a[2]), "" if a[1] == b[1] else MONTHS[int(b[1]) - 1] + " ", int(b[2])]


## Is it being played for real on this day ("2027-04-09")?
static func is_on(e: Dictionary, today: String) -> bool:
	return today >= e.first and today <= e.last
