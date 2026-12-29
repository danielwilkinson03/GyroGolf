class_name GolferNames
## Invented golfers. Names are put together from lists that leave out the surnames of well-known
## players, so nobody here is meant to be a real person.

const FIRST: Array[String] = ["Aldo", "Bram", "Caspian", "Dario", "Emeka", "Fintan", "Goran", "Hollis", "Ivo", "Jomar", "Kellan", "Lucan", "Mateus", "Niko", "Oskar", "Pascal", "Quill", "Rafe", "Soren", "Tobias", "Umar", "Vito", "Wendell", "Yannick", "Zeke", "Arlo", "Benedikt", "Cormac", "Dexter", "Enzo", "Ferris"]
const LAST: Array[String] = ["Ashgrove", "Brindlemere", "Callowmere", "Dunmarrow", "Eastvold", "Farrowby", "Glenholt", "Harkwell", "Ivermoor", "Jessamy", "Kestrane", "Larkmoor", "Mossgate", "Norcastle", "Oakhollow", "Pendrift", "Quenby", "Ravensdal", "Stonebeck", "Thistlewick", "Underhay", "Vantongel", "Westerfold", "Yarrowby", "Zellwick", "Abernook", "Birkfold", "Coppersfield", "Drumlane", "Elmstrand", "Fennimoor", "Grenwald", "Hazelrigg", "Inverlane", "Kirkenhall", "Lindenmar", "Marrowind"]


## A full name for each number. Different for every number below 31 x 37.
static func of(number: int) -> String:
	return "%s %s" % [FIRST[posmod(number, FIRST.size())], LAST[posmod(number * 11 + 5, LAST.size())]]


## Short enough for the ball labels and the scorecard, such as "I. Harkwell".
static func short(number: int) -> String:
	return "%s. %s" % [FIRST[posmod(number, FIRST.size())][0], LAST[posmod(number * 11 + 5, LAST.size())]]
