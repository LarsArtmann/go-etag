import ETagSpec.EntityTag
import ETagSpec.GoModel

/-!
# Conformance theorems: what the transcribed Go parser is proven to do

These theorems are about the Lean transcription of the Go parser (`ETagSpec.Go`), not about Go.
The corpus (`ETagSpec.Corpus`, replayed by the tests in `entitytag/conformance*_test.go`) shows that the real Go
code agrees with the transcription on its inputs. Only both together say something about Go, and
only for inputs near the corpus.

* `matchesIfMatch_eq_ifMatchHolds`: `MatchesIfMatch` evaluates a field value as RFC 9110 §13.1.1
  says. Its only distance to the RFC is D3: it cannot represent `""`.
* `parseETag_iff`: `ParseETag` returns exactly what the RFC model returns, unless the opaque-tag
  interior is outside `etagc` (D2), the tag is the empty one (D3), or the input is padded with
  whitespace that is not OWS (D5).
* `extractRawETags_of_parseETagList`, `parseETagList_of_parseETagList` and
  `matchesIfNoneMatch_eq`: on a value that is a well-formed list of entity-tags, the lenient read
  is exact, so D4 lives in malformed values only.
* `extractRawETags_tag_junk` and `extractRawETags_junk`: what D4 comes to. Junk costs only its own
  element. Behind an entity-tag and its junk the scanner continues exactly as if the value began
  at the next comma, and it keeps every element found before.
-/

namespace ETagSpec.Conformance

/-! ## Facts in the shapes the proofs need -/

/-- `(l ++ [DQUOTE]).dropLast = l`, for the cons form other lemmas produce. -/
theorem dropLast_cons_snoc (v : List Char) (c : Char) : (c :: (v ++ ['"'])).dropLast = c :: v := by
  show (((c :: v) ++ ['"'] : List Char)).dropLast = c :: v
  exact List.dropLast_concat

theorem getLast?_cons_snoc (v : List Char) (c : Char) : (c :: (v ++ ['"'])).getLast? = some '"' := by
  show (((c :: v) ++ ['"'] : List Char)).getLast? = some '"'
  exact List.getLast?_concat

theorem eq_nil_of_isEmpty {l : List Char} (h : l.isEmpty = true) : l = [] := by
  cases l with
  | nil => rfl
  | cons => exact Bool.noConfusion h

/-- The tags the Go parser can represent are the RFC's tags without the empty ones (D3). -/
theorem mem_nonEmpty_iff (u : ETag) (ts : List ETag) :
    u ∈ Go.nonEmpty ts ↔ u ∈ ts ∧ u.value ≠ [] := by simp [Go.nonEmpty]

/-- A predicate that is false on the empty tag sees the same elements on both sides. -/
theorem any_nonEmpty (p : ETag → Bool) (hp : ∀ u, u.value = [] → p u = false) (ts : List ETag) :
    (Go.nonEmpty ts).any p = ts.any p := by
  induction ts with
  | nil => rfl
  | cons u ts ih =>
      rw [Go.nonEmpty_cons, Go.keepNonEmpty]
      by_cases hu : u.value.isEmpty = true
      · rw [ite_eq_left hu, List.any_cons, hp u (eq_nil_of_isEmpty hu), Bool.false_or, ih]
      · rw [ite_eq_right hu]
        simp only [List.any_cons, ih]

/-- Weak comparison against the empty opaque value, for a current tag that is not empty. -/
theorem weakEq_false_of_empty {cur u : ETag} (hcur : cur.value ≠ []) (hu : u.value = []) :
    cur.weakEq u = false := by
  show (cur.value == u.value) = false
  rw [hu]
  cases hb : (cur.value == ([] : List Char)) with
  | false => rfl
  | true => exact absurd (beq_iff_eq.mp hb) hcur

/-- `List.any` over the `(strength, value)` pairs the Go model returns. -/
theorem any_map_pairs (p : ETag → Bool) (l : List ETag) :
    (l.map (fun t => (t.strength, t.value))).any (fun tag => p ⟨tag.1, tag.2⟩) = l.any p :=
  (List.any_map (f := fun t : ETag => (t.strength, t.value)) (p := fun tag => p ⟨tag.1, tag.2⟩)).trans
    rfl

/-! ## The strict field parse of `MatchesIfMatch` -/

/-- `fieldTail` is the RFC list tail with the empty entity-tags removed. -/
theorem fieldTail_eq : ∀ (fuel : Nat) (rest : List Char), rest.length ≤ fuel →
    Go.fieldTail fuel rest = (parseETagListTail fuel rest).map Go.nonEmpty := by
  intro fuel
  induction fuel with
  | zero =>
      intro rest hlen
      cases rest with
      | nil => rfl
      | cons => simp at hlen
  | succ fuel ih =>
      intro rest hlen
      rw [Go.fieldTail_succ, parseETagListTail_succ]
      match h : rest.dropWhile isOws with
      | [] => rfl
      | separator :: after =>
          show
            (if separator = ',' then
              match ETag.parsePrefix (after.dropWhile isOws) with
              | some (t, rest') => (Go.fieldTail fuel rest').map (Go.keepNonEmpty t)
              | none => Go.fieldTail fuel after
            else none) =
            ((if separator = ',' then
              match ETag.parsePrefix (after.dropWhile isOws) with
              | some (t, rest') => (parseETagListTail fuel rest').map (t :: ·)
              | none => parseETagListTail fuel after
            else none).map Go.nonEmpty)
          by_cases hcomma : separator = ','
          · rw [ite_eq_left hcomma, ite_eq_left hcomma]
            cases hparse : ETag.parsePrefix (after.dropWhile isOws) with
            | some parsed =>
                obtain ⟨t, rest'⟩ := parsed
                have hlen'' : rest'.length ≤ fuel := by
                  have h2 := ETag.parsePrefix_length hparse
                  have h3 := length_dropWhile_le isOws after
                  have h1 := length_dropWhile_le isOws rest
                  rw [h, List.length_cons] at h1
                  omega
                show (Go.fieldTail fuel rest').map (Go.keepNonEmpty t)
                  = ((parseETagListTail fuel rest').map (t :: ·)).map Go.nonEmpty
                rw [ih rest' hlen'']
                cases parseETagListTail fuel rest' <;> simp [Go.nonEmpty_cons]
            | none =>
                have hlen' : after.length ≤ fuel := by
                  have h1 := length_dropWhile_le isOws rest
                  rw [h, List.length_cons] at h1
                  omega
                show Go.fieldTail fuel after = (parseETagListTail fuel after).map Go.nonEmpty
                exact ih after hlen'
          · rw [ite_eq_right hcomma, ite_eq_right hcomma]
            rfl

/-- The transcribed `parsePrecondition`, written as a function of the RFC verdict. -/
def goVerdict : Precondition → Option (Bool × List ETag)
  | .any => some (true, [])
  | .tags ts => some (false, Go.nonEmpty ts)
  | .malformed => none

/-- The list branch of `parsePrecondition` accepts exactly the values the RFC accepts as lists, and
returns the RFC's tags without the empty ones (D3). -/
theorem goList_eq (cs : List Char) : Go.goList cs = (parseETagList cs).map Go.nonEmpty := by
  simp only [Go.goList, parseETagList]
  cases hparse : ETag.parsePrefix (cs.dropWhile isOws) with
  | none =>
      show Go.fieldTail cs.length (cs.dropWhile isOws)
        = (parseETagListTail cs.length (cs.dropWhile isOws)).map Go.nonEmpty
      exact fieldTail_eq cs.length _ (length_dropWhile_le isOws cs)
  | some parsed =>
      obtain ⟨t, rest⟩ := parsed
      show (Go.fieldTail rest.length rest).map (Go.keepNonEmpty t)
        = ((parseETagListTail rest.length rest).map (t :: ·)).map Go.nonEmpty
      rw [fieldTail_eq rest.length rest (Nat.le_refl rest.length)]
      cases parseETagListTail rest.length rest <;> simp [Go.nonEmpty_cons]

/-- `parsePrecondition` accepts exactly the values the RFC accepts: `*`, or a list of entity-tags.
The tags it returns are the RFC's tags without the empty ones (D3). -/
theorem parseField_eq (cs : List Char) : Go.parseField cs = goVerdict (Precondition.parse cs) := by
  by_cases hw : trimOws cs == ['*']
  · rw [Go.parseField, Precondition.parse, ite_eq_left hw, ite_eq_left hw]
    rfl
  · rw [Go.parseField, Precondition.parse, ite_eq_right hw, ite_eq_right hw, goList_eq]
    cases parseETagList cs <;> simp [goVerdict]

/-- `MatchesIfMatch` gives the RFC's verdict for every current entity-tag that is not the empty one.
On a malformed value it answers "no match", as RFC 9110 §13.1.1 step 3 requires. -/
theorem matchesIfMatch_eq_ifMatchHolds (cs : List Char) (cur : ETag) (hcur : cur.value ≠ []) :
    Go.matchesIfMatch cs cur = ifMatchHolds (Precondition.parse cs) (some cur) := by
  rw [Go.matchesIfMatch, parseField_eq]
  cases hparse : Precondition.parse cs with
  | any => rfl
  | malformed => rfl
  | tags ts =>
      show (Go.nonEmpty ts).any cur.strongEq = ifMatchHolds (.tags ts) (some cur)
      cases hany : (Go.nonEmpty ts).any cur.strongEq with
      | true =>
          obtain ⟨u, hu, he⟩ := List.any_eq_true.mp hany
          obtain ⟨h1, h2, h3⟩ := (ETag.strongEq_iff).mp he
          have hu' : u ∈ ts := ((mem_nonEmpty_iff u ts).1 hu).1
          rw [(ifMatchHolds_iff cur ts).2 ⟨h1, u, hu', h2, h3.symm⟩]
      | false =>
          have hno : ifMatchHolds (.tags ts) (some cur) = false := by
            cases him : ifMatchHolds (.tags ts) (some cur) with
            | false => rfl
            | true =>
                obtain ⟨hstr, u, hu, hustr, hval⟩ := (ifMatchHolds_iff cur ts).mp him
                have hmem : u ∈ Go.nonEmpty ts :=
                  (mem_nonEmpty_iff u ts).2 ⟨hu, by rw [hval]; exact hcur⟩
                have hstrong : cur.strongEq u = true := (ETag.strongEq_iff).2 ⟨hstr, hustr, hval.symm⟩
                rw [List.any_eq_true.mpr ⟨u, hmem, hstrong⟩] at hany
                exact absurd hany (by simp)
          rw [hno]

/-! ## The lenient element scanner -/

/-- Every OWS character is something other than a comma. -/
theorem all_ne_comma_of_isOws {o : List Char} (h : o.all isOws = true) :
    o.all (fun c => c != ',') = true := by
  induction o with
  | nil => rfl
  | cons c o ih =>
      simp only [List.all_cons, Bool.and_eq_true] at h
      have hc : (c != ',') = true := by
        have h1 : isOws c = true := h.1
        simp only [isOws, Bool.or_eq_true, beq_iff_eq] at h1
        rcases h1 with rfl | rfl <;> decide
      simp only [List.all_cons, hc, ih h.2, Bool.true_and]

/-- Every OWS character is ASCII whitespace. -/
theorem all_isWs_of_isOws {o : List Char} (h : o.all isOws = true) : o.all Go.isWs = true := by
  induction o with
  | nil => rfl
  | cons c o ih =>
      simp only [List.all_cons, Bool.and_eq_true] at h ⊢
      have h1 : isOws c = true := h.1
      simp only [isOws, Bool.or_eq_true, beq_iff_eq] at h1
      rcases h1 with rfl | rfl <;> exact ⟨by decide, ih h.2⟩

/-- The outside state passes over anything but a comma. -/
theorem scan_outside_cons (c : Char) (hc : c ≠ ',') (rest : List Char) (acc : List (List Char)) :
    Go.scan .outside (c :: rest) [] acc = Go.scan .outside rest [] acc := by simp [Go.scan, hc]

/-- From the outside state, junk runs up to the next comma and costs nothing. -/
theorem scan_outside_skip : ∀ (j : List Char), j.all (fun c => c != ',') = true →
    ∀ (rest : List Char) (acc : List (List Char)),
    Go.scan .outside (j ++ ',' :: rest) [] acc = Go.scan .expecting rest [] acc := by
  intro j
  induction j with
  | nil => intro _ rest acc; simp [Go.scan]
  | cons c j ih =>
      intro hj rest acc
      simp only [List.all_cons, Bool.and_eq_true] at hj
      have hc : c ≠ ',' := by simpa using hj.1
      rw [List.cons_append, scan_outside_cons c hc, ih hj.2 rest acc]

/-- From the outside state, a value without a comma yields nothing. -/
theorem scan_outside_all : ∀ (j : List Char), j.all (fun c => c != ',') = true →
    ∀ (acc : List (List Char)), Go.scan .outside j [] acc = acc.reverse := by
  intro j
  induction j with
  | nil => intro _ acc; rfl
  | cons c j ih =>
      intro hj acc
      simp only [List.all_cons, Bool.and_eq_true] at hj
      have hc : c ≠ ',' := by simpa using hj.1
      rw [scan_outside_cons c hc]
      exact ih hj.2 acc

/-- The expecting state skips whitespace. -/
theorem scan_expecting_ws : ∀ (o : List Char), o.all Go.isWs = true →
    ∀ (rest : List Char) (acc : List (List Char)),
    Go.scan .expecting (o ++ rest) [] acc = Go.scan .expecting rest [] acc := by
  intro o
  induction o with
  | nil => intro _ rest acc; rfl
  | cons c o ih =>
      intro ho rest acc
      simp only [List.all_cons, Bool.and_eq_true] at ho
      rw [List.cons_append]
      have step : Go.scan .expecting (c :: (o ++ rest)) [] acc = Go.scan .expecting (o ++ rest) [] acc := by
        simp [Go.scan, ho.1]
      rw [step]
      exact ih ho.2 rest acc

/-- The expecting state skips OWS. -/
theorem scan_expecting_ows {o : List Char} (ho : o.all isOws = true) (rest : List Char)
    (acc : List (List Char)) :
    Go.scan .expecting (o ++ rest) [] acc = Go.scan .expecting rest [] acc :=
  scan_expecting_ws o (all_isWs_of_isOws ho) rest acc

/-- An empty element: a comma at the start of the value or right after another comma. -/
theorem scan_expecting_comma (rest : List Char) (acc : List (List Char)) :
    Go.scan .expecting (',' :: rest) [] acc = Go.scan .expecting rest [] acc := by simp [Go.scan]

/-- Inside an element, every byte but DQUOTE is data. -/
theorem scan_inside_cons (c : Char) (hc : c ≠ '"') (cur rest : List Char) (acc : List (List Char)) :
    Go.scan .inside (c :: rest) cur acc = Go.scan .inside rest (c :: cur) acc := by simp [Go.scan, hc]

/-- The first DQUOTE inside an element closes it. -/
theorem scan_inside_close (cur rest : List Char) (acc : List (List Char)) :
    Go.scan .inside ('"' :: rest) cur acc = Go.scan .outside rest [] (('"' :: cur).reverse :: acc) := by
  simp [Go.scan]

/-- The inside state consumes data up to the first DQUOTE, which closes the element. -/
theorem scan_inside_data : ∀ (v : List Char), v.all (fun c => c != '"') = true →
    ∀ (cur rest : List Char) (acc : List (List Char)),
    Go.scan .inside (v ++ '"' :: rest) cur acc
      = Go.scan .outside rest [] ((cur.reverse ++ v ++ ['"']) :: acc) := by
  intro v
  induction v with
  | nil =>
      intro _ cur rest acc
      rw [List.nil_append, List.append_nil, scan_inside_close, List.reverse_cons]
  | cons c v ih =>
      intro hv cur rest acc
      simp only [List.all_cons, Bool.and_eq_true] at hv
      have hc : c ≠ '"' := by simpa using hv.1
      rw [List.cons_append, scan_inside_cons c hc, ih hv.2]
      simp [List.reverse_cons]

/-- The expecting state reads one entity-tag and ends in the outside state with that tag emitted. -/
theorem scan_expecting_tag (t : ETag) (ht : t.valid = true) (rest : List Char) (acc : List (List Char)) :
    Go.scan .expecting (t.render ++ rest) [] acc = Go.scan .outside rest [] (t.render :: acc) := by
  obtain ⟨st, v⟩ := t
  simp only [ETag.valid] at ht
  have hv : v.all (fun c => c != '"') = true := all_ne_quote_of_isEtagc ht
  have hw : Go.isWs '"' = false := by decide
  have hw2 : Go.isWs 'W' = false := by decide
  cases st with
  | strong =>
      have hr : ETag.render ⟨.strong, v⟩ ++ rest = '"' :: (v ++ ('"' :: rest)) := by
        simp [ETag.render, quote]
      have step : Go.scan .expecting ('"' :: (v ++ ('"' :: rest))) [] acc
          = Go.scan .inside (v ++ ('"' :: rest)) ['"'] acc := by
        simp [Go.scan, hw]
      calc Go.scan .expecting (ETag.render ⟨.strong, v⟩ ++ rest) [] acc
          = Go.scan .inside (v ++ ('"' :: rest)) ['"'] acc := by rw [hr]; exact step
        _ = Go.scan .outside rest [] ((['"'].reverse ++ v ++ ['"']) :: acc) :=
              scan_inside_data v hv ['"'] rest acc
        _ = Go.scan .outside rest [] (ETag.render ⟨.strong, v⟩ :: acc) := rfl
  | weak =>
      have hr : ETag.render ⟨.weak, v⟩ ++ rest = 'W' :: '/' :: '"' :: (v ++ ('"' :: rest)) := by
        simp [ETag.render, quote]
      have step : Go.scan .expecting ('W' :: '/' :: '"' :: (v ++ ('"' :: rest))) [] acc
          = Go.scan .inside (v ++ ('"' :: rest)) ['"', '/', 'W'] acc := by
        simp [Go.scan, hw2]
      calc Go.scan .expecting (ETag.render ⟨.weak, v⟩ ++ rest) [] acc
          = Go.scan .inside (v ++ ('"' :: rest)) ['"', '/', 'W'] acc := by rw [hr]; exact step
        _ = Go.scan .outside rest [] ((['"', '/', 'W'].reverse ++ v ++ ['"']) :: acc) :=
              scan_inside_data v hv ['"', '/', 'W'] rest acc
        _ = Go.scan .outside rest [] (ETag.render ⟨.weak, v⟩ :: acc) := rfl

/-- From either the outside or the expecting state, the scanner reproduces a well-formed list tail
exactly: it emits every element's rendered form, in order. -/
theorem scan_tail : ∀ (fuel : Nat) (rest : List Char) (ts : List ETag) (acc : List (List Char)),
    rest.length ≤ fuel → parseETagListTail fuel rest = some ts →
    Go.scan .outside rest [] acc = acc.reverse ++ ts.map ETag.render
      ∧ Go.scan .expecting rest [] acc = acc.reverse ++ ts.map ETag.render := by
  intro fuel
  induction fuel with
  | zero =>
      intro rest ts acc hlen ht
      cases rest with
      | nil =>
          have ht' : some ([] : List ETag) = some ts := ht
          obtain ⟨rfl⟩ := ht'
          simp only [List.map_nil, List.append_nil]
          exact ⟨rfl, rfl⟩
      | cons => simp at hlen
  | succ fuel ih =>
      intro rest ts acc hlen ht
      rw [parseETagListTail_succ] at ht
      cases hr : rest.dropWhile isOws with
      | nil =>
          rw [hr] at ht
          have ht' : some ([] : List ETag) = some ts := ht
          obtain ⟨rfl⟩ := ht'
          obtain ⟨front, hall, hrest⟩ := exists_prefix_of_dropWhile rest [] hr
          rw [List.append_nil] at hrest
          simp only [List.map_nil, List.append_nil]
          rw [hrest]
          refine ⟨scan_outside_all front (all_ne_comma_of_isOws hall) acc, ?_⟩
          rw [← List.append_nil front]
          exact scan_expecting_ows hall [] acc
      | cons separator after =>
          rw [hr] at ht
          have ht' :
              (if separator = ',' then
                match ETag.parsePrefix (after.dropWhile isOws) with
                | some (t, rest') => (parseETagListTail fuel rest').map (t :: ·)
                | none => parseETagListTail fuel after
              else none) = some ts := ht
          have hlen' : after.length ≤ fuel := by
            have h1 := length_dropWhile_le isOws rest
            rw [hr, List.length_cons] at h1
            omega
          obtain ⟨front, hall, hrest⟩ := exists_prefix_of_dropWhile rest (separator :: after) hr
          by_cases hcomma : separator = ','
          · subst hcomma
            have ht'' :
                (match ETag.parsePrefix (after.dropWhile isOws) with
                | some (t, rest') => (parseETagListTail fuel rest').map (t :: ·)
                | none => parseETagListTail fuel after) = some ts := ht'
            rw [hrest, scan_outside_skip front (all_ne_comma_of_isOws hall), scan_expecting_ows hall,
              scan_expecting_comma after acc]
            cases hparse : ETag.parsePrefix (after.dropWhile isOws) with
            | some parsed =>
                obtain ⟨t, rest'⟩ := parsed
                rw [hparse] at ht''
                have ht3 : (parseETagListTail fuel rest').map (t :: ·) = some ts := ht''
                obtain ⟨front1, hall1, hafter⟩ :=
                  exists_prefix_of_dropWhile after (t.render ++ rest') (ETag.render_parsePrefix hparse).symm
                have hstep : Go.scan .expecting after [] acc
                    = Go.scan .outside rest' [] (t.render :: acc) := by
                  rw [hafter, scan_expecting_ows hall1]
                  exact scan_expecting_tag t (ETag.parsePrefix_valid hparse) rest' acc
                have hl : rest'.length ≤ after.length := by
                  simp only [hafter, List.length_append]
                  omega
                cases htail : parseETagListTail fuel rest' with
                | none => rw [htail] at ht3; simp at ht3
                | some ts' =>
                    rw [htail] at ht3
                    obtain ⟨rfl⟩ := Option.some.inj ht3
                    obtain ⟨h1, _⟩ := ih rest' ts' (t.render :: acc) (by omega) htail
                    rw [hstep, h1]
                    simp
            | none =>
                rw [hparse] at ht''
                have ht3 : parseETagListTail fuel after = some ts := ht''
                exact ⟨(ih after ts acc hlen' ht3).2, (ih after ts acc hlen' ht3).2⟩
          · rw [ite_eq_right hcomma] at ht'
            simp at ht'

/-- The scanner is exact on every well-formed list: it returns the rendered form of each element, in
order, empty elements included. -/
theorem extractRawETags_of_parseETagList {cs : List Char} {ts : List ETag}
    (h : parseETagList cs = some ts) : Go.extractRawETags cs = ts.map ETag.render := by
  rw [Go.extractRawETags]
  simp only [parseETagList] at h
  cases hparse : ETag.parsePrefix (cs.dropWhile isOws) with
  | none =>
      rw [hparse] at h
      have hlist : parseETagListTail cs.length (cs.dropWhile isOws) = some ts := h
      obtain ⟨front, hall, hcs⟩ := exists_prefix_of_dropWhile cs (cs.dropWhile isOws) rfl
      rw [hcs, scan_expecting_ows hall]
      exact (scan_tail cs.length (cs.dropWhile isOws) ts [] (length_dropWhile_le isOws cs) hlist).2
  | some parsed =>
      obtain ⟨t, rest⟩ := parsed
      rw [hparse] at h
      have h' : (parseETagListTail rest.length rest).map (t :: ·) = some ts := h
      obtain ⟨front, hall, hcs⟩ :=
        exists_prefix_of_dropWhile cs (t.render ++ rest) (ETag.render_parsePrefix hparse).symm
      rw [hcs, scan_expecting_ows hall, scan_expecting_tag t (ETag.parsePrefix_valid hparse)]
      cases htail : parseETagListTail rest.length rest with
      | none => rw [htail] at h'; simp at h'
      | some ts' =>
          rw [htail] at h'
          obtain ⟨rfl⟩ := Option.some.inj h'
          exact (scan_tail rest.length rest ts' (t.render :: []) (Nat.le_refl rest.length) htail).1

/-! ## Salvage (D4): junk costs only its own element -/

/-- What one run of the scanner emits, written without the accumulator. -/
def emitted (s : Go.Scan) (rest cur : List Char) : List (List Char) := Go.scan s rest cur []

/-- Elements found earlier come first, whatever the rest of the input adds. -/
theorem scan_acc : ∀ (s : Go.Scan) (rest cur : List Char) (acc : List (List Char)),
    Go.scan s rest cur acc = acc.reverse ++ emitted s rest cur := by
  intro s rest
  induction rest generalizing s with
  | nil => intro _ acc; simp [Go.scan, emitted]
  | cons c rest ih =>
      intro cur acc
      rw [emitted]
      cases s <;> simp only [Go.scan] <;> split <;> (try split) <;> (try split) <;> simp only [ih] <;>
        simp [List.reverse_cons, List.append_assoc]

/-- D4, said precisely: junk costs only its own element. After an entity-tag and the junk that
follows it, the scanner is exactly where it would be had the input begun at the separating comma,
and every element found before is kept. -/
theorem extractRawETags_tag_junk (t : ETag) (ht : t.valid = true) {j : List Char}
    (hj : j.all (fun c => c != ',') = true) (rest : List Char) :
    Go.extractRawETags (t.render ++ (j ++ ',' :: rest)) = t.render :: Go.extractRawETags rest := by
  show Go.scan .expecting (t.render ++ (j ++ ',' :: rest)) [] []
    = t.render :: Go.scan .expecting rest [] []
  rw [scan_expecting_tag t ht (j ++ ',' :: rest) [], scan_outside_skip j hj rest [t.render],
    scan_acc]
  simp [emitted]

/-- Junk that ends the value costs nothing either: the entity-tag before it is returned alone. -/
theorem extractRawETags_tag_junk_end (t : ETag) (ht : t.valid = true) (j : List Char)
    (hj : j.all (fun c => c != ',') = true) : Go.extractRawETags (t.render ++ j) = [t.render] := by
  show Go.scan .expecting (t.render ++ j) [] [] = [t.render]
  rw [scan_expecting_tag t ht j [], scan_outside_all j hj]
  rfl

/-- An element that does not begin like an entity-tag is junk: it is skipped up to the next comma,
and the scanner continues as if the input began there. -/
theorem extractRawETags_junk (c : Char) (hws : Go.isWs c = false) (hc : c ≠ ',') (hq : c ≠ '"')
    (hw : c ≠ 'W') {j : List Char} (hj : j.all (fun c => c != ',') = true) (rest : List Char) :
    Go.extractRawETags (c :: (j ++ ',' :: rest)) = Go.extractRawETags rest := by
  show Go.scan .expecting (c :: (j ++ ',' :: rest)) [] [] = Go.scan .expecting rest [] []
  have step : Go.scan .expecting (c :: (j ++ ',' :: rest)) [] []
      = Go.scan .outside (j ++ ',' :: rest) [] [] := by
    simp [Go.scan, hws, hc, hq, hw]
  rw [step, scan_outside_skip j hj rest []]

/-! ## `ParseETag` -/

/-- `strings.TrimSpace` leaves a value alone that neither starts nor ends with ASCII whitespace. -/
theorem asciiTrim_cons_snoc (pre : Char) (mid : List Char) (last : Char) (hpre : Go.isWs pre = false)
    (hlast : Go.isWs last = false) :
    Go.asciiTrim (pre :: (mid ++ [last])) = pre :: (mid ++ [last]) := by
  have h1 : (pre :: (mid ++ [last])).dropWhile Go.isWs = pre :: (mid ++ [last]) := by
    simp [List.dropWhile, hpre]
  have h2 : (pre :: (mid ++ [last])).reverse = last :: (mid.reverse ++ [pre]) := by simp
  have h3 : (last :: (mid.reverse ++ [pre])).dropWhile Go.isWs = last :: (mid.reverse ++ [pre]) := by
    simp [List.dropWhile, hlast]
  show (((pre :: (mid ++ [last])).dropWhile Go.isWs).reverse.dropWhile Go.isWs).reverse = _
  rw [h1, h2, h3]
  simp

theorem render_strong (v : List Char) : ETag.render ⟨.strong, v⟩ = '"' :: (v ++ ['"']) := rfl

theorem render_weak (v : List Char) : ETag.render ⟨.weak, v⟩ = 'W' :: '/' :: '"' :: (v ++ ['"']) := rfl

/-- `TrimSpace` leaves the rendering of an entity-tag alone: it starts with `W` or DQUOTE and ends
with DQUOTE. -/
theorem asciiTrim_render (st : Strength) (v : List Char) :
    Go.asciiTrim (ETag.render ⟨st, v⟩) = ETag.render ⟨st, v⟩ := by
  have hw : Go.isWs '"' = false := by decide
  have hw2 : Go.isWs 'W' = false := by decide
  cases st with
  | strong => exact asciiTrim_cons_snoc '"' v '"' hw hw
  | weak => exact asciiTrim_cons_snoc 'W' ('/' :: '"' :: v) '"' hw2 hw

/-- `Go.parseETag` in terms of what `TrimSpace` left of the input. -/
theorem parseETag_of_trim {input trimmed : List Char} (htrim : Go.asciiTrim input = trimmed) :
    Go.parseETag input =
      (if (List.take 2 trimmed : List Char) == ['W', '/'] then
        if Go.quoted (List.drop 2 trimmed) then some (.weak, Go.interior (List.drop 2 trimmed)) else none
      else if Go.quoted trimmed then some (.strong, Go.interior trimmed) else none) := by
  rw [Go.parseETag, htrim]

/-- `quoted` holds for a rendering that starts with the opening DQUOTE. -/
theorem quoted_render (c : Char) (v' : List Char) :
    Go.quoted (ETag.render ⟨.strong, c :: v'⟩) = true := by
  simp [render_strong, Go.quoted, Go.interior, dropLast_cons_snoc, getLast?_cons_snoc]

/-- `interior` returns the opaque value of a rendering that starts with the opening DQUOTE. -/
theorem interior_render (c : Char) (v' : List Char) :
    Go.interior (ETag.render ⟨.strong, c :: v'⟩) = c :: v' := by
  simp [render_strong, Go.interior, dropLast_cons_snoc]

/-- Completeness: `ParseETag` reads back the rendering of any non-empty opaque value. -/
theorem parseETag_rendered (st : Strength) (c : Char) (v' : List Char) {input : List Char}
    (htrim : Go.asciiTrim input = ETag.render ⟨st, c :: v'⟩) :
    Go.parseETag input = some (st, c :: v') := by
  rw [parseETag_of_trim htrim]
  cases st with
  | strong =>
      have hnep : ¬ (((List.take 2 (ETag.render ⟨.strong, c :: v'⟩) : List Char) == ['W', '/']) = true) := by
        simp [render_strong]
      simp only [ite_eq_right hnep, quoted_render, reduceIte, interior_render]
  | weak =>
      have hwp : ((List.take 2 (ETag.render ⟨.weak, c :: v'⟩) : List Char) == ['W', '/']) = true := by
        simp [render_weak]
      have hdrop : List.drop 2 (ETag.render ⟨.weak, c :: v'⟩) = ETag.render ⟨.strong, c :: v'⟩ := by
        simp [render_weak, render_strong]
      simp only [ite_eq_left hwp, hdrop, quoted_render, reduceIte, interior_render]

/-- `ParseETag` reads a rendered non-empty entity-tag back, whatever its opaque value contains. -/
theorem parseETag_render {st : Strength} {c : Char} {v' : List Char} :
    Go.parseETag (ETag.render ⟨st, c :: v'⟩) = some (st, c :: v') :=
  parseETag_rendered st c v' (asciiTrim_render st (c :: v'))

/-- `ParseETag` rejects the rendered empty entity-tag `""` and `W/""` (D3). -/
theorem parseETag_render_empty (st : Strength) : Go.parseETag (ETag.render ⟨st, []⟩) = none := by
  rw [parseETag_of_trim (asciiTrim_render st [])]
  cases st with
  | strong =>
      have hnep : ¬ (((List.take 2 (ETag.render ⟨.strong, []⟩) : List Char) == ['W', '/']) = true) := by
        simp [render_strong]
      have hq : Go.quoted (ETag.render ⟨.strong, []⟩) = false := by
        rw [render_strong]
        rfl
      rw [ite_eq_right hnep, hq]
      simp
  | weak =>
      have hwp : ((List.take 2 (ETag.render ⟨.weak, []⟩) : List Char) == ['W', '/']) = true := by
        simp [render_weak]
      have hdrop : List.drop 2 (ETag.render ⟨.weak, []⟩) = ETag.render ⟨.strong, []⟩ := by
        simp [render_weak, render_strong]
      have hq : Go.quoted (ETag.render ⟨.strong, []⟩) = false := by
        rw [render_strong]
        rfl
      rw [ite_eq_left hwp, hdrop, hq]
      simp

/-- `quoted` accepting means an opening DQUOTE, a non-empty interior and a closing DQUOTE. -/
theorem quoted_iff {l : List Char} : Go.quoted l = true ↔ ∃ c v, l = '"' :: c :: (v ++ ['"']) := by
  cases l with
  | nil =>
      constructor
      · intro h; exact Bool.noConfusion h
      · intro h
        obtain ⟨_, _, heq⟩ := h
        simp at heq
  | cons a l =>
      by_cases ha : a = '"'
      · subst ha
        constructor
        · intro h
          simp only [Go.quoted, reduceIte, Bool.and_eq_true, beq_iff_eq] at h
          obtain ⟨hlast, hne⟩ := h
          obtain ⟨ys, hys⟩ := List.getLast?_eq_some_iff.mp hlast
          cases ys with
          | nil =>
              obtain ⟨_, hl⟩ := List.cons.inj hys
              subst hl
              simp [Go.interior] at hne
          | cons c v =>
              obtain ⟨_, hl⟩ := List.cons.inj hys
              subst hl
              cases v with
              | nil => simp [Go.interior] at hne
              | cons c' v' => exact ⟨c', v', by simp⟩
        · rintro ⟨c, v, heq⟩
          obtain ⟨_, hl⟩ := List.cons.inj heq
          subst hl
          simp only [Go.quoted, reduceIte, Bool.and_eq_true, beq_iff_eq]
          have hlast : (('"' :: c :: v) ++ ['"'] : List Char).getLast? = some '"' := List.getLast?_concat
          exact ⟨hlast, by simp [Go.interior, dropLast_cons_snoc]⟩
      · have hq : Go.quoted (a :: l) = false := by simp [Go.quoted, ha]
        constructor
        · intro h
          rw [hq] at h
          exact Bool.noConfusion h
        · rintro ⟨_, _, heq⟩
          exact absurd (List.cons.inj heq).1 ha

/-- Soundness of `ParseETag`: whatever it accepts is a rendered entity-tag with a non-empty opaque
value, and that rendering is exactly what `TrimSpace` left of the input. -/
theorem parseETag_sound {cs : List Char} {st : Strength} {v : List Char}
    (h : Go.parseETag cs = some (st, v)) : v ≠ [] ∧ Go.asciiTrim cs = ETag.render ⟨st, v⟩ := by
  rw [parseETag_of_trim rfl] at h
  by_cases hw : ((List.take 2 (Go.asciiTrim cs) : List Char) == ['W', '/']) = true
  · rw [ite_eq_left hw] at h
    split at h
    · next hq =>
        simp only [Option.some.injEq, Prod.mk.injEq] at h
        obtain ⟨rfl, rfl⟩ := h
        obtain ⟨c, u, heq⟩ := (quoted_iff).mp hq
        have hinterior : Go.interior ('"' :: c :: (u ++ ['"'])) = c :: u := by
          simp [Go.interior, dropLast_cons_snoc]
        have hv : Go.interior (List.drop 2 (Go.asciiTrim cs)) = c :: u := by
          rw [heq]
          exact hinterior
        have htake : List.take 2 (Go.asciiTrim cs) = ['W', '/'] := beq_iff_eq.mp hw
        rw [hv]
        refine ⟨by simp, ?_⟩
        rw [take2_weak htake]
        simp [heq, ETag.render, quote]
    · simp at h
  · rw [ite_eq_right hw] at h
    split at h
    · next hq =>
        simp only [Option.some.injEq, Prod.mk.injEq] at h
        obtain ⟨rfl, rfl⟩ := h
        obtain ⟨c, u, heq⟩ := (quoted_iff).mp hq
        have hinterior : Go.interior ('"' :: c :: (u ++ ['"'])) = c :: u := by
          simp [Go.interior, dropLast_cons_snoc]
        have hv : Go.interior (Go.asciiTrim cs) = c :: u := by
          rw [heq]
          exact hinterior
        rw [hv]
        exact ⟨by simp, by simp [heq, ETag.render, quote]⟩
    · simp at h

/-- Completeness of `ParseETag` up to D5: every entity-tag the RFC model accepts in the trimmed
input is returned, as long as it is not the empty one. -/
theorem parseETag_of_parse {cs : List Char} {t : ETag} (htrim : Go.asciiTrim cs = trimOws cs)
    (h : ETag.parse (trimOws cs) = some t) (hne : t.value ≠ []) :
    Go.parseETag cs = some (t.strength, t.value) := by
  have hr : ETag.render t = trimOws cs := (ETag.render_parse h).2
  obtain ⟨st, v⟩ := t
  cases v with
  | nil => exact absurd rfl hne
  | cons c v' => exact parseETag_rendered st c v' (htrim.trans hr.symm)

/-- `ParseETag` and the RFC model return the same tag for every input and tag where none of D2, D3
and D5 applies. Every other difference is one of them: an opaque value the RFC cannot accept is
D2, the empty tag is D3, and another input that trims to the same text is D5. -/
theorem parseETag_iff {cs : List Char} {st : Strength} {v : List Char}
    (htrim : Go.asciiTrim cs = trimOws cs) (hv : (ETag.mk st v).valid = true) (hne : v ≠ []) :
    Go.parseETag cs = some (st, v) ↔ ETag.parse (trimOws cs) = some ⟨st, v⟩ := by
  constructor
  · intro h
    obtain ⟨_, hr⟩ := parseETag_sound h
    rw [htrim] at hr
    rw [hr, ETag.parse_render _ hv]
  · intro h
    have hne' : (ETag.mk st v).value ≠ [] := hne
    exact parseETag_of_parse htrim h hne'

/-! ## `ParseETagList` and `MatchesIfNoneMatch` on well-formed input -/

/-- Every element of a well-formed list tail is a valid entity-tag. -/
theorem parseETagListTail_valid : ∀ (fuel : Nat) (rest : List Char) (ts : List ETag),
    parseETagListTail fuel rest = some ts → ∀ t, t ∈ ts → t.valid = true := by
  intro fuel
  induction fuel with
  | zero =>
      intro rest ts ht t hmem
      cases rest with
      | nil =>
          have ht' : some ([] : List ETag) = some ts := ht
          obtain ⟨rfl⟩ := ht'
          simp at hmem
      | cons => simp [parseETagListTail] at ht
  | succ fuel ih =>
      intro rest ts ht t hmem
      rw [parseETagListTail_succ] at ht
      cases hr : rest.dropWhile isOws with
      | nil =>
          rw [hr] at ht
          have ht' : some ([] : List ETag) = some ts := ht
          obtain ⟨rfl⟩ := ht'
          simp at hmem
      | cons separator after =>
          rw [hr] at ht
          have ht' :
              (if separator = ',' then
                match ETag.parsePrefix (after.dropWhile isOws) with
                | some (t, rest') => (parseETagListTail fuel rest').map (t :: ·)
                | none => parseETagListTail fuel after
              else none) = some ts := ht
          by_cases hcomma : separator = ','
          · subst hcomma
            have ht'' :
                (match ETag.parsePrefix (after.dropWhile isOws) with
                | some (t, rest') => (parseETagListTail fuel rest').map (t :: ·)
                | none => parseETagListTail fuel after) = some ts := ht'
            cases hparse : ETag.parsePrefix (after.dropWhile isOws) with
            | some parsed =>
                obtain ⟨t', rest'⟩ := parsed
                rw [hparse] at ht''
                have ht3 : (parseETagListTail fuel rest').map (t' :: ·) = some ts := ht''
                cases htail : parseETagListTail fuel rest' with
                | none => rw [htail] at ht3; simp at ht3
                | some ts' =>
                    rw [htail] at ht3
                    obtain ⟨rfl⟩ := Option.some.inj ht3
                    rcases List.mem_cons.mp hmem with hhead | htail'
                    · rw [hhead]
                      exact ETag.parsePrefix_valid hparse
                    · exact ih rest' ts' htail _ htail'
            | none =>
                rw [hparse] at ht''
                have ht3 : parseETagListTail fuel after = some ts := ht''
                exact ih after ts ht3 t hmem
          · rw [ite_eq_right hcomma] at ht'
            simp at ht'

/-- Every element of a well-formed list is a valid entity-tag. -/
theorem parseETagList_valid {cs : List Char} {ts : List ETag} (h : parseETagList cs = some ts) :
    ∀ t, t ∈ ts → t.valid = true := by
  simp only [parseETagList] at h
  cases hparse : ETag.parsePrefix (cs.dropWhile isOws) with
  | none =>
      rw [hparse] at h
      have hlist : parseETagListTail cs.length (cs.dropWhile isOws) = some ts := h
      exact parseETagListTail_valid cs.length _ ts hlist
  | some parsed =>
      obtain ⟨t, rest⟩ := parsed
      rw [hparse] at h
      have h' : (parseETagListTail rest.length rest).map (t :: ·) = some ts := h
      cases htail : parseETagListTail rest.length rest with
      | none => rw [htail] at h'; simp at h'
      | some ts' =>
          rw [htail] at h'
          obtain ⟨rfl⟩ := Option.some.inj h'
          intro u hmem
          rcases List.mem_cons.mp hmem with hhead | htail'
          · rw [hhead]
            exact ETag.parsePrefix_valid hparse
          · exact parseETagListTail_valid rest.length _ ts' htail _ htail'

/-- So `ParseETagList` returns exactly the RFC's tags on a well-formed list, without the empty ones
(D3). -/
theorem parseETagList_of_parseETagList {cs : List Char} {ts : List ETag}
    (h : parseETagList cs = some ts) :
    Go.parseETagList cs = (Go.nonEmpty ts).map (fun t => (t.strength, t.value)) := by
  rw [Go.parseETagList, extractRawETags_of_parseETagList h]
  clear h
  induction ts with
  | nil => rfl
  | cons t ts ih =>
      obtain ⟨st, v⟩ := t
      cases v with
      | nil =>
          simp only [List.map_cons, List.filterMap_cons, parseETag_render_empty, ih, Go.nonEmpty_cons,
            Go.keepNonEmpty, List.isEmpty_nil, reduceIte]
      | cons c v' =>
          simp only [List.map_cons, List.filterMap_cons, parseETag_render, ih, Go.nonEmpty_cons,
            Go.keepNonEmpty, List.isEmpty_cons, Bool.false_eq_true, ite_false]

/-- On a well-formed value whose ends carry no whitespace but OWS, the lenient `MatchesIfNoneMatch`
gives the RFC 9110 §13.1.2 verdict for every current entity-tag that is not the empty one. D4
lives in malformed values only, and D5 in values padded with other whitespace. -/
theorem matchesIfNoneMatch_eq (cs : List Char) (cur : ETag) (hcur : cur.value ≠ [])
    (htrim : Go.asciiTrim cs = trimOws cs) (hwf : Precondition.parse cs ≠ .malformed) :
    Go.matchesIfNoneMatch cs cur = !ifNoneMatchHolds (Precondition.parse cs) (some cur) := by
  rw [Go.matchesIfNoneMatch, htrim]
  by_cases hw : trimOws cs == ['*']
  · have hfield : Precondition.parse cs = .any := by
      rw [Precondition.parse, ite_eq_left hw]
    rw [hw, hfield]
    rfl
  · have hwf' : (trimOws cs == ['*']) = false := by
      cases hb : (trimOws cs == ['*']) with
      | false => rfl
      | true => exact absurd hb hw
    rw [Precondition.parse, ite_eq_right hw, hwf']
    cases hl : parseETagList cs with
    | none =>
        have hmal : Precondition.parse cs = .malformed := by
          rw [Precondition.parse, ite_eq_right hw, hl]
        exact absurd hmal hwf
    | some ts =>
        rw [parseETagList_of_parseETagList hl, any_map_pairs cur.weakEq,
          any_nonEmpty cur.weakEq (fun u hu => weakEq_false_of_empty hcur hu) ts]
        show ts.any cur.weakEq = !(!(ts.any cur.weakEq))
        rw [Bool.not_not]

end ETagSpec.Conformance
