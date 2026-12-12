/-!
# RFC 7232 §2.3 entity-tags as an executable specification

The grammar (RFC 7232 §2.3, unchanged in RFC 9110 §8.8.3):

    entity-tag = [ weak ] opaque-tag
    weak       = %x57.2F ; "W/", case-sensitive
    opaque-tag = DQUOTE *etagc DQUOTE
    etagc      = %x21 / %x23-7E / obs-text
                ; VCHAR except double quotes, plus obs-text

"Previously, opaque-tag was defined to be a quoted-string; thus, some recipients might perform
backslash unescaping. Servers therefore ought to avoid backslash characters in entity tags"
(RFC 9110 §8.8.3; RFC 7232 Appendix A changed the ABNF "to not use quoted-string, thus avoiding
escaping issues"). So a backslash is an `etagc` like any other, and DQUOTE only closes a tag.

RFC 9110 writes the weakness indicator as `%s"W/"` but keeps the prose "prefixing its opaque value
with "W/" (case-sensitive)". This model follows RFC 7232 and the prose: `w/"a"` is no entity-tag.

Nothing here needs Mathlib.
-/

namespace ETagSpec

/-! ## Grammar -/

/-- `etagc = %x21 / %x23-7E / obs-text`: VCHAR except DQUOTE, plus obs-text. -/
def isEtagc (c : Char) : Bool :=
  c.toNat == 0x21 || (0x23 ≤ c.toNat && c.toNat ≤ 0x7E) || 0x80 ≤ c.toNat

@[simp] theorem isEtagc_quote : isEtagc '"' = false := by decide

/-- A DQUOTE is never an `etagc`, so inside `opaque-tag` it can only be the closing quote. -/
theorem ne_quote_of_isEtagc {c : Char} (h : isEtagc c = true) : c ≠ '"' := by
  intro he
  rw [he] at h
  exact absurd h (by decide)

/-- A valid opaque value contains no DQUOTE at all. -/
theorem all_ne_quote_of_isEtagc {cs : List Char} (h : cs.all isEtagc = true) :
    cs.all (fun c => c != '"') = true := by
  induction cs with
  | nil => simp
  | cons c cs ih =>
      simp only [List.all_cons, Bool.and_eq_true] at h ⊢
      exact ⟨by simpa using ne_quote_of_isEtagc h.1, ih h.2⟩

/-- `OWS = *( SP / HTAB )` (RFC 9110 §5.6.3). -/
def isOws (c : Char) : Bool := c == ' ' || c == '\t'

/-- Whether the weakness indicator `W/` is present. -/
inductive Strength : Type where
  | strong
  | weak
  deriving DecidableEq, Repr, Ord

/-- `entity-tag = [ weak ] opaque-tag`: an opaque value plus a strength. -/
structure ETag where
  /-- Whether the weakness indicator `W/` is present. -/
  strength : Strength
  /-- Opaque characters between the quotes. May be empty: RFC 7232 §2.3 lists `ETag: ""`. -/
  value : List Char
  deriving DecidableEq, Repr

/-- `opaque-tag = DQUOTE *etagc DQUOTE`: every opaque character is an `etagc`. -/
def ETag.valid (t : ETag) : Bool := t.value.all isEtagc

/-- `opaque-tag = DQUOTE *etagc DQUOTE`. -/
def quote (value : List Char) : List Char := '"' :: (value ++ ['"'])

def ETag.render (t : ETag) : List Char :=
  match t.strength with
  | .strong => quote t.value
  | .weak => 'W' :: '/' :: quote t.value

theorem ETag.render_starts_non_ows (t : ETag) (rest : List Char) :
    ∃ c cs, t.render ++ rest = c :: cs ∧ isOws c = false := by
  obtain ⟨st, chars⟩ := t
  cases st <;> exact ⟨_, _, rfl, by decide⟩

/-! ## Parsing -/

/-- Consumes `*etagc DQUOTE` from the front of `cs`, accumulating the opaque characters in reverse
in `acc`. Fails on a character that is neither `etagc` nor DQUOTE, or when the closing DQUOTE is
missing. -/
def scanOpaque : List Char → List Char → Option (List Char × List Char)
  | [], _ => none
  | c :: rest, acc =>
      if c = '"' then some (acc.reverse, rest)
      else if isEtagc c then scanOpaque rest (c :: acc) else none

/-- Soundness: a successful scan yields only `etagc` characters and consumed exactly the opaque
characters followed by the closing DQUOTE. -/
theorem scanOpaque_sound {cs acc o r : List Char} (hacc : acc.all isEtagc = true)
    (h : scanOpaque cs acc = some (o, r)) :
    o.all isEtagc = true ∧ ∃ o', cs = o' ++ '"' :: r ∧ o = acc.reverse ++ o' := by
  induction cs generalizing acc with
  | nil => simp [scanOpaque] at h
  | cons c rest ih =>
    simp only [scanOpaque] at h
    split at h
    · next hc =>
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      exact ⟨by simpa using hacc, [], by simp [hc]⟩
    · split at h
      · next hc =>
        obtain ⟨h1, o', hs, ho⟩ := ih (by simp [hc, hacc]) h
        have ho' : o = acc.reverse ++ c :: o' := by simp [ho]
        subst ho'
        exact ⟨h1, c :: o', by simp [hs], rfl⟩
      · simp at h

/-- Completeness: every all-`etagc` value closes. -/
theorem scanOpaque_quote {o acc : List Char} (ho : o.all isEtagc = true)
    (hacc : acc.all isEtagc = true) (rest : List Char) :
    scanOpaque (o ++ '"' :: rest) acc = some (acc.reverse ++ o, rest) := by
  induction o generalizing acc with
  | nil => simp [scanOpaque]
  | cons c o' ih =>
    rw [List.all_cons, Bool.and_eq_true] at ho
    have hc : isEtagc c = true := ho.1
    have hne : c ≠ '"' := ne_quote_of_isEtagc hc
    have hacc' : (c :: acc).all isEtagc = true := by simp [hc, hacc]
    simp only [List.cons_append, scanOpaque, ite_eq_right hne, ite_eq_left hc, ih ho.2 hacc']
    simp [List.reverse_cons]

/-- Parses `DQUOTE *etagc DQUOTE` from the front of `cs` and labels it with `strength`. -/
def ETag.parseWith (strength : Strength) (cs : List Char) : Option (ETag × List Char) :=
  match cs with
  | '"' :: rest =>
      match scanOpaque rest [] with
      | some (value, r) => some (ETag.mk strength value, r)
      | none => none
  | _ => none

/-- A quoted value reduces `parseWith` to the opaque scan. -/
theorem ETag.parseWith_quote (strength : Strength) (rest : List Char) :
    ETag.parseWith strength ('"' :: rest) =
      match scanOpaque rest [] with
      | some (value, r) => some (ETag.mk strength value, r)
      | none => none := rfl

/-- Soundness: a parsed tag carries the strength it was labelled with, is valid, and its quoted
value is exactly the consumed input. -/
theorem ETag.parseWith_sound {strength : Strength} {cs : List Char} {t : ETag} {rest : List Char}
    (h : ETag.parseWith strength cs = some (t, rest)) :
    t.strength = strength ∧ t.valid ∧ cs = '"' :: (t.value ++ ['"'] ++ rest) := by
  simp only [ETag.parseWith] at h
  split at h
  · split at h
    · next value r heq =>
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      obtain ⟨hvalid, _, hs, ho⟩ := scanOpaque_sound (by simp) heq
      simp only [List.reverse_nil, List.nil_append] at ho
      subst ho
      exact ⟨rfl, hvalid, by simp [hs]⟩
    · simp at h
  · simp at h

/-- Completeness: a quoted valid value parses back. -/
theorem ETag.parseWith_render (strength : Strength) {value : List Char}
    (hv : value.all isEtagc = true) (rest : List Char) :
    ETag.parseWith strength ('"' :: (value ++ '"' :: rest)) = some (ETag.mk strength value, rest) := by
  rw [ETag.parseWith_quote, scanOpaque_quote hv (by simp) rest]
  rfl

/-- A value starting `W/` (the case-sensitive weakness indicator) splits off exactly that prefix. -/
theorem take2_weak {cs : List Char} (h : cs.take 2 = ['W', '/']) : cs = 'W' :: '/' :: cs.drop 2 := by
  cases cs with
  | nil => simp at h
  | cons a cs =>
    cases cs with
    | nil => simp at h
    | cons b cs => simp_all

/-- `quote value ++ rest` is an opening DQUOTE, the quoted value, a closing DQUOTE, then `rest`. -/
theorem quote_append (value rest : List Char) :
    quote value ++ rest = '"' :: (value ++ '"' :: rest) := by simp [quote]

/-- Parses one `entity-tag` from the front of `cs` and returns it with the unconsumed remainder. -/
def ETag.parsePrefix (cs : List Char) : Option (ETag × List Char) :=
  if cs.take 2 = ['W', '/'] then ETag.parseWith .weak (cs.drop 2) else ETag.parseWith .strong cs

/-- Completeness: every tag renders to input that parses back to it. -/
theorem ETag.parsePrefix_render (t : ETag) (hv : t.valid = true) (rest : List Char) :
    ETag.parsePrefix (t.render ++ rest) = some (t, rest) := by
  obtain ⟨st, chars⟩ := t
  simp only [ETag.valid] at hv
  cases st with
  | strong =>
      have h : (quote chars ++ rest).take 2 ≠ ['W', '/'] := by simp [quote]
      show ETag.parsePrefix (quote chars ++ rest) = some (ETag.mk .strong chars, rest)
      rw [ETag.parsePrefix, ite_eq_right h, quote_append, ETag.parseWith_render .strong hv rest]
  | weak =>
      have h1 : (('W' :: '/' :: quote chars) ++ rest).take 2 = ['W', '/'] := by rfl
      have h2 : (('W' :: '/' :: quote chars) ++ rest).drop 2 = quote chars ++ rest := by rfl
      show ETag.parsePrefix (('W' :: '/' :: quote chars) ++ rest) = some (ETag.mk .weak chars, rest)
      rw [ETag.parsePrefix, ite_eq_left h1, h2, quote_append, ETag.parseWith_render .weak hv rest]

/-- Soundness: whatever was parsed renders back to exactly the consumed input. -/
theorem ETag.render_parsePrefix {cs : List Char} {t : ETag} {rest : List Char}
    (h : ETag.parsePrefix cs = some (t, rest)) : t.render ++ rest = cs := by
  simp only [ETag.parsePrefix] at h
  split at h
  · next hw =>
    obtain ⟨hst, _, hs⟩ := ETag.parseWith_sound h
    obtain ⟨st, value⟩ := t
    subst hst
    rw [take2_weak hw, hs]
    simp [ETag.render, quote]
  · obtain ⟨hst, _, hs⟩ := ETag.parseWith_sound h
    obtain ⟨st, value⟩ := t
    subst hst
    rw [hs]
    simp [ETag.render, quote]

theorem ETag.parsePrefix_valid {cs : List Char} {t : ETag} {rest : List Char}
    (h : ETag.parsePrefix cs = some (t, rest)) : t.valid = true := by
  simp only [ETag.parsePrefix] at h
  split at h <;> exact (ETag.parseWith_sound h).2.1

/-- A rendered entity-tag is at least the two quotes. -/
theorem ETag.render_length (t : ETag) : 2 ≤ t.render.length := by
  obtain ⟨st, chars⟩ := t
  cases st <;> simp [ETag.render, quote, List.length_append]

/-- Parsing never invents input: the remainder is strictly shorter than the parsed input. -/
theorem ETag.parsePrefix_length {cs : List Char} {t : ETag} {rest : List Char}
    (h : ETag.parsePrefix cs = some (t, rest)) : rest.length < cs.length := by
  rw [← ETag.render_parsePrefix h, List.length_append]
  have := ETag.render_length t
  omega

/-- Parses a whole value as one `entity-tag`. -/
def ETag.parse (cs : List Char) : Option ETag :=
  match ETag.parsePrefix cs with
  | some (t, rest) => if rest.isEmpty then some t else none
  | none => none

/-- Completeness: every valid tag renders to input that parses back to it. -/
theorem ETag.parse_render (t : ETag) (hv : t.valid = true) : ETag.parse t.render = some t := by
  have h := ETag.parsePrefix_render t hv []
  rw [List.append_nil] at h
  rw [ETag.parse, h]
  simp

/-- Soundness: whatever was parsed is valid and renders back to exactly the input. So `parse`
accepts exactly the language of `entity-tag`. -/
theorem ETag.render_parse {cs : List Char} {t : ETag} (h : ETag.parse cs = some t) :
    t.valid = true ∧ t.render = cs := by
  rw [ETag.parse] at h
  split at h
  · next t' rest h' =>
    split at h
    · next hr =>
      simp only [Option.some.injEq] at h
      subst h
      have hr' : rest = [] := by simpa using hr
      have hrender := ETag.render_parsePrefix (rest := rest) h'
      rw [hr', List.append_nil] at hrender
      exact ⟨ETag.parsePrefix_valid h', hrender⟩
    · simp at h
  · simp at h

/-! ## Precondition lists

RFC 9110 defines both fields as `If-Match = "*" / #entity-tag` and `If-None-Match = "*" /
#entity-tag` (§13.1.1, §13.1.2; RFC 7232 §3.1 and §3.2 wrote `1#entity-tag`). The list rule is the
recipient form of RFC 9110 §5.6.1.2: "A recipient MUST parse and ignore a reasonable number of empty
list elements", `#element => [ element ] *( OWS "," OWS [ element ] )`. An empty value, a leading or
trailing comma and empty elements between commas are therefore well-formed lists.
-/

/-- Parses everything after the first element: `*( OWS "," OWS [ entity-tag ] )` (RFC 9110 §5.6.1.2).
An empty element is allowed, and so is a remainder of only OWS; any other non-empty content that is
not an entity-tag fails the whole value. `fuel` bounds the number of separators; one separator costs
one comma, so the input length is always enough. -/
def parseETagListTail : Nat → List Char → Option (List ETag)
  | _, [] => some []
  | 0, _ => none
  | fuel + 1, rest =>
      match rest.dropWhile isOws with
      | [] => some []
      | separator :: after =>
          if separator = ',' then
            match ETag.parsePrefix (after.dropWhile isOws) with
            | some (t, rest') => (parseETagListTail fuel rest').map (t :: ·)
            | none => parseETagListTail fuel after
          else none

/-- Parses a whole value as a list of entity-tags. `some ts` only when every non-empty element is
an entity-tag; a value with any other non-empty content is `none`. -/
def parseETagList (cs : List Char) : Option (List ETag) :=
  match ETag.parsePrefix (cs.dropWhile isOws) with
  | some (t, rest) => (parseETagListTail rest.length rest).map (t :: ·)
  | none => parseETagListTail cs.length (cs.dropWhile isOws)

/-- `dropWhile` never lengthens a list. -/
theorem length_dropWhile_le (p : Char → Bool) : ∀ cs : List Char, (cs.dropWhile p).length ≤ cs.length
  | [] => by simp
  | c :: cs => by
      by_cases hp : p c = true
      · rw [show (c :: cs).dropWhile p = cs.dropWhile p by simp [List.dropWhile, hp]]
        exact Nat.le_succ_of_le (length_dropWhile_le p cs)
      · have hp' : p c = false := by simpa using hp
        rw [show (c :: cs).dropWhile p = c :: cs by simp [List.dropWhile, hp']]
        exact Nat.le_refl _

/-- Whatever `dropWhile` leaves came out of the list, behind a prefix it dropped. -/
theorem exists_prefix_of_dropWhile {p : Char → Bool} : ∀ (cs l : List Char), cs.dropWhile p = l →
    ∃ front, front.all p = true ∧ cs = front ++ l
  | [], _, h => ⟨[], by simp, h⟩
  | c :: cs, l, h => by
      by_cases hp : p c = true
      · have h' := h
        rw [show (c :: cs).dropWhile p = cs.dropWhile p by simp [List.dropWhile, hp]] at h'
        obtain ⟨front, hall, heq⟩ := exists_prefix_of_dropWhile cs l h'
        exact ⟨c :: front, by simp [hall, hp], by simp [heq]⟩
      · have hp' : p c = false := by simpa using hp
        rw [show (c :: cs).dropWhile p = c :: cs by simp [List.dropWhile, hp']] at h
        exact ⟨[], by simp, h⟩

/-- A list that satisfies `p` everywhere is dropped entirely. -/
theorem dropWhile_of_all {p : Char → Bool} : ∀ {cs : List Char}, cs.all p = true → cs.dropWhile p = []
  | [], _ => rfl
  | c :: cs, h => by
      simp only [List.all_cons, Bool.and_eq_true] at h
      simp only [List.dropWhile, h.1]
      exact dropWhile_of_all h.2

/-- A remainder of only OWS ends the list: the last `OWS "," OWS [ entity-tag ]` had no element. -/
theorem parseETagListTail_ows : ∀ (fuel : Nat) (rest : List Char), rest.length ≤ fuel →
    rest.all isOws = true → parseETagListTail fuel rest = some []
  | _, [], _, _ => by simp [parseETagListTail]
  | 0, _ :: _, hlen, _ => by simp at hlen
  | _ + 1, _ :: _, _, hows => by simp only [parseETagListTail, dropWhile_of_all hows]

/-- The step of the tail on any remainder. Lean's own equations for the function split the remainder
into `[]` and `a :: as`; this form is the one proofs use on a variable remainder. -/
theorem parseETagListTail_succ (fuel : Nat) (rest : List Char) :
    parseETagListTail (fuel + 1) rest =
      match rest.dropWhile isOws with
      | [] => some []
      | separator :: after =>
          if separator = ',' then
            match ETag.parsePrefix (after.dropWhile isOws) with
            | some (t, rest') => (parseETagListTail fuel rest').map (t :: ·)
            | none => parseETagListTail fuel after
          else none := by
  cases rest <;> simp [parseETagListTail]

/-- `, entity-tag` for every further element, with one SP of OWS as in RFC 7232's examples. -/
def ETag.renderListSeparators : List ETag → List Char
  | [] => []
  | t :: ts => ',' :: ' ' :: (t.render ++ ETag.renderListSeparators ts)

/-- The canonical wire form of a list of entity-tags, as a sender must generate it
(RFC 9110 §5.6.1.1: `element *( OWS "," OWS element )`). -/
def ETag.renderList : List ETag → List Char
  | [] => []
  | t :: ts => t.render ++ ETag.renderListSeparators ts

/-- A rendered entity-tag does not start with OWS, so no OWS is dropped before it. -/
theorem dropWhile_isOws_render (t : ETag) (rest : List Char) :
    (t.render ++ rest).dropWhile isOws = t.render ++ rest := by
  obtain ⟨c, cs, hs, hc⟩ := t.render_starts_non_ows rest
  rw [hs]
  simp [List.dropWhile, hc]

theorem parseETagListTail_renderListSeparators : ∀ (fuel : Nat) (ts : List ETag),
    (∀ t ∈ ts, t.valid = true) → ts.length ≤ fuel →
    parseETagListTail fuel (ETag.renderListSeparators ts) = some ts := by
  intro fuel
  induction fuel with
  | zero =>
    intro ts _ hlen
    cases ts with
    | nil => simp [parseETagListTail, ETag.renderListSeparators]
    | cons => simp at hlen
  | succ fuel ih =>
    intro ts hvalid hlen
    cases ts with
    | nil => simp [parseETagListTail, ETag.renderListSeparators]
    | cons t ts =>
      have hlen' : ts.length ≤ fuel := by
        rw [List.length_cons] at hlen
        exact Nat.le_of_succ_le_succ hlen
      have h1 := dropWhile_isOws_render t (ETag.renderListSeparators ts)
      have h0 : (' ' :: (t.render ++ ETag.renderListSeparators ts)).dropWhile isOws
          = t.render ++ ETag.renderListSeparators ts := by simp [List.dropWhile, isOws, h1]
      have hcomma : (',' :: ' ' :: (t.render ++ ETag.renderListSeparators ts)).dropWhile isOws
          = ',' :: ' ' :: (t.render ++ ETag.renderListSeparators ts) := by simp [List.dropWhile, isOws]
      simp only [ETag.renderListSeparators, parseETagListTail, hcomma, h0,
        ETag.parsePrefix_render t (hvalid t (by simp)),
        ih ts (fun u hu => hvalid u (by simp [hu])) hlen', Option.map_some, reduceIte]

/-- Every further element renders to at least the separator, so the input length is enough fuel. -/
theorem ETag.renderListSeparators_length (ts : List ETag) :
    ts.length ≤ (ETag.renderListSeparators ts).length := by
  induction ts with
  | nil => simp [ETag.renderListSeparators]
  | cons t ts ih =>
    simp only [ETag.renderListSeparators, List.length_cons, List.length_append]
    have := ETag.render_length t
    omega

/-- Soundness and completeness of list parsing on well-formed input: every rendered list of valid
tags parses back to exactly the tags it was rendered from. -/
theorem parseETagList_renderList {ts : List ETag} (hvalid : ∀ t ∈ ts, t.valid = true) :
    parseETagList (ETag.renderList ts) = some ts := by
  cases ts with
  | nil =>
    simp [ETag.renderList, parseETagList, ETag.parsePrefix, ETag.parseWith, parseETagListTail]
  | cons t ts =>
    have h1 := dropWhile_isOws_render t (ETag.renderListSeparators ts)
    have h2 := parseETagListTail_renderListSeparators (ETag.renderListSeparators ts).length ts
      (fun u hu => hvalid u (by simp [hu])) (ETag.renderListSeparators_length ts)
    simp [ETag.renderList, parseETagList, h1, ETag.parsePrefix_render t (hvalid t (by simp)), h2]

/-! ## Comparison (RFC 7232 §2.3.2) -/

/-- Weak comparison: opaque-tags match character-by-character, regardless of either being weak. -/
def ETag.weakEq (a b : ETag) : Bool := a.value == b.value

/-- Strong comparison: both are not weak, and their opaque-tags match character-by-character. -/
def ETag.strongEq (a b : ETag) : Bool :=
  (a.strength == .strong) && (b.strength == .strong) && a.weakEq b

/-- Strong comparison holds exactly when both entity-tags are strong and share their opaque value. -/
theorem ETag.strongEq_iff {a b : ETag} :
    a.strongEq b = true ↔ a.strength = .strong ∧ b.strength = .strong ∧ a.value = b.value := by
  simp only [ETag.strongEq, ETag.weakEq, Bool.and_assoc, Bool.and_eq_true, beq_iff_eq]

theorem ETag.weakEq_comm (a b : ETag) : a.weakEq b = b.weakEq a := by
  simp only [ETag.weakEq, Bool.beq_comm]

theorem ETag.strongEq_comm (a b : ETag) : a.strongEq b = b.strongEq a := by
  simp only [ETag.strongEq, ETag.weakEq]
  simp only [Bool.beq_comm, Bool.and_comm, Bool.and_left_comm]

theorem ETag.weakEq_of_strongEq {a b : ETag} (h : a.strongEq b = true) : a.weakEq b = true := by
  simp only [ETag.strongEq, Bool.and_assoc, Bool.and_eq_true] at h
  exact of_decide_eq_true h.2.2

theorem ETag.weakEq_refl (a : ETag) : a.weakEq a = true := by simp [ETag.weakEq]

theorem ETag.weakEq_symm {a b : ETag} (h : a.weakEq b = true) : b.weakEq a = true := by
  rw [ETag.weakEq_comm]
  exact h

theorem ETag.weakEq_trans {a b c : ETag} (h1 : a.weakEq b = true) (h2 : b.weakEq c = true) :
    a.weakEq c = true := by
  simp [ETag.weakEq] at h1 h2 ⊢
  exact h1.trans h2

/-- A strong entity-tag always matches itself under strong comparison. -/
theorem ETag.strongEq_self_of_strong {a : ETag} (h : a.strength = .strong) : a.strongEq a = true := by
  simp [ETag.strongEq, ETag.weakEq_refl, h]

/-- A weak entity-tag never matches anything under strong comparison, not even itself:
this is why `If-Match: W/"x"` can never be satisfied. -/
theorem ETag.not_strongEq_of_weak {a b : ETag} (h : a.strength = .weak) : a.strongEq b = false := by
  simp [ETag.strongEq, h]

/-- The example table of RFC 7232 §2.3.2, machine-checked. -/
example :
    (ETag.mk .weak ['1']).strongEq (ETag.mk .weak ['1']) = false ∧
    (ETag.mk .weak ['1']).weakEq (ETag.mk .weak ['1']) = true ∧
    (ETag.mk .weak ['1']).strongEq (ETag.mk .weak ['2']) = false ∧
    (ETag.mk .weak ['1']).weakEq (ETag.mk .weak ['2']) = false ∧
    (ETag.mk .weak ['1']).strongEq (ETag.mk .strong ['1']) = false ∧
    (ETag.mk .weak ['1']).weakEq (ETag.mk .strong ['1']) = true ∧
    (ETag.mk .strong ['1']).strongEq (ETag.mk .strong ['1']) = true ∧
    (ETag.mk .strong ['1']).weakEq (ETag.mk .strong ['1']) = true := by
  decide

/-! ## Precondition evaluation (RFC 9110 §13.1.1, §13.1.2) -/

/-- A parsed `If-Match` or `If-None-Match` field value. -/
inductive Precondition where
  /-- `*` -/
  | any
  /-- A list of entity-tags. -/
  | tags (ts : List ETag)
  /-- Neither `*` nor a list of entity-tags: the "otherwise" step of §13.1.1 / §13.1.2. -/
  | malformed
  deriving DecidableEq

/-- Strips leading and trailing OWS. -/
def trimOws (cs : List Char) : List Char :=
  ((cs.dropWhile isOws).reverse.dropWhile isOws).reverse

def Precondition.parse (cs : List Char) : Precondition :=
  if trimOws cs == ['*'] then .any
  else
    match parseETagList cs with
    | some ts => .tags ts
    | none => .malformed

/-- RFC 9110 §13.1.2: the If-None-Match condition holds (perform the method) unless the field is
`*` with a current representation, or a listed tag weakly matches the current entity-tag. -/
def ifNoneMatchHolds (field : Precondition) (current : Option ETag) : Bool :=
  match field with
  | .any => current.isNone
  | .tags ts => !current.any (fun t => ts.any (t.weakEq))
  | .malformed => true

/-- RFC 9110 §13.1.1: the If-Match condition holds only if the field is `*` with a current
representation, or a listed tag strongly matches the current entity-tag. -/
def ifMatchHolds (field : Precondition) (current : Option ETag) : Bool :=
  match field with
  | .any => current.isSome
  | .tags ts => current.any (fun t => ts.any (t.strongEq))
  | .malformed => false

/-- Strong comparison refines weak comparison: a current entity-tag that satisfies a list-form
If-Match also falsifies a list-form If-None-Match carrying the same tags. -/
theorem ifNoneMatchHolds_false_of_ifMatchHolds (t : ETag) (ts : List ETag)
    (h : ifMatchHolds (.tags ts) (some t) = true) : ifNoneMatchHolds (.tags ts) (some t) = false := by
  simp only [ifMatchHolds, Option.any_some, List.any_eq_true] at h
  obtain ⟨u, hu, heu⟩ := h
  simp only [ifNoneMatchHolds, Option.any_some, Bool.not_eq_false']
  rw [List.any_eq_true]
  exact ⟨u, hu, ETag.weakEq_of_strongEq heu⟩

/-- No weak current entity-tag ever satisfies a list-form If-Match. -/
theorem ifMatchHolds_not_of_weak_current (t : ETag) (ts : List ETag) (hw : t.strength = .weak) :
    ifMatchHolds (.tags ts) (some t) = false := by
  simp only [ifMatchHolds, Option.any_some, List.any_eq_false]
  intro u _
  simp [ETag.not_strongEq_of_weak hw]

/-- The If-None-Match condition fails exactly when a listed tag is weakly equal to the current one. -/
theorem ifNoneMatchHolds_iff (t : ETag) (ts : List ETag) :
    ifNoneMatchHolds (.tags ts) (some t) = true ↔ ∀ u ∈ ts, u.value ≠ t.value := by
  simp only [ifNoneMatchHolds, Option.any_some]
  rw [Bool.not_eq_true', List.any_eq_false]
  constructor
  · intro h u hu he
    exact h u hu (by simp [ETag.weakEq, he])
  · intro h u hu hweak
    refine h u hu ?_
    simp only [ETag.weakEq, beq_iff_eq] at hweak
    exact hweak.symm

/-- The If-Match condition holds exactly when the current tag is strong and a listed tag is
strongly equal to it. -/
theorem ifMatchHolds_iff (t : ETag) (ts : List ETag) :
    ifMatchHolds (.tags ts) (some t) = true ↔
      t.strength = .strong ∧ ∃ u ∈ ts, u.strength = .strong ∧ u.value = t.value := by
  simp only [ifMatchHolds, Option.any_some, List.any_eq_true, ETag.strongEq, ETag.weakEq,
    Bool.and_assoc, Bool.and_eq_true, beq_iff_eq]
  constructor
  · rintro ⟨u, hu, h1, h2, h3⟩
    exact ⟨h1, u, hu, h2, h3.symm⟩
  · rintro ⟨h1, u, hu, h2, h3⟩
    exact ⟨u, hu, h1, h2, h3.symm⟩

end ETagSpec
