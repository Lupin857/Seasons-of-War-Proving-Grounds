extends RefCounted

# Shop and battle tests borrow the Map screen, never the live rules instance.
var _saved := {}

func active() -> bool:
	return not _saved.is_empty()

func suspend(s, game) -> void:
	if not active():
		_saved = {"rules":s.rules, "fixture":s.fixture, "choice":s.choice, "index":s.choice_index,
			"selected":s.selected.duplicate(), "cue":s.order_cue.duplicate(), "round":s.animated_score_round}
	s.choice = ""
	s.choice_index = -1
	s.selected.clear()
	s.order_cue.clear()
	s.fixture = true
	s.rules = game
	s.map_glossary = game.inspection_glossary()
	s.merchant.reset_motion()

func resume(s) -> void:
	s.rules = _saved.rules
	s.fixture = _saved.fixture
	s.map_glossary = s.rules.inspection_glossary()
	s.choice = _saved.choice
	s.choice_index = _saved.index
	s.selected = _saved.selected
	s.order_cue = _saved.cue
	s.animated_score_round = _saved.round
	_saved.clear()
	s.merchant.reset_motion()
	s.render()
