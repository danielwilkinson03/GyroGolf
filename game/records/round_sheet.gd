class_name RoundSheet
extends UiScreen
## One saved round: its card, how it was played, and sharing it as a picture.

var _round: RoundRecord
var _removed: Callable


## removed() is called when the player removes it.
func _init(r: RoundRecord, removed := Callable()) -> void:
	super()
	_round = r
	_removed = removed


func build() -> void:
	backing()
	var r := _round
	var under := "%s  ·  %s  ·  %s, wind %s%s" % [ScoreWords.date(r.at), ScorecardSheet.format_name(r.card.format), Kit.temperature(r.temp_c, ui.settings.units), Kit.wind(r.wind_ms, ui.settings.units), ", rain" if r.rain else ""]
	var one: Array[RoundRecord] = [r]
	var s := GolfStats.summary(one)
	var facts := Kit.row([], 48)
	if s.putts >= 0.0:
		var putts := 0
		for h: Dictionary in r.stats.values():
			putts += maxi(h.putts, 0)
		for f: Array in [["Putts", str(putts)], ["Fairways", ScoreWords.percent(s.fairways)], ["Greens", ScoreWords.percent(s.greens)], ["Average drive", "–" if s.drive_m < 0.0 else Kit.distance(s.drive_m, ui.settings.units)]]:
			facts.add_child(Kit.column([Kit.label(f[0], "Small"), Kit.label(f[1], "Stat")], 0))
	var title := r.course_name if r.course_name != "" else "Round"
	page(title, Kit.column([Kit.label(under, "Small", true), Kit.label(ScorecardSheet.result(r.card), "Heading", true), Kit.scroll(Kit.column([ScorecardSheet.table(r.card), facts]))], 12), [
		Kit.button("", _ask, "Quiet", "trash"), Kit.button("Share", func() -> void: ui.records.share_round(r), "Primary")])
	var heading: Label = body.find_children("*", "Label", true, false)[0]
	heading.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS


func _ask() -> void:
	ui.open(ConfirmSheet.new("Remove this round?", "Your averages, bests and handicap are worked out again without it. Achievements stay.", "Remove round", func() -> void:
		ui.records.remove_round(_round.id)
		ui.close(self)
		if _removed.is_valid():
			_removed.call()))
