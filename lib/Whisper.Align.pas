(* @abstract(Aligns the text of record (a book's words) with the words of a
  transcription, so every book word gets the time it is spoken - or is
  marked as not spoken: the core of syncing an EPUB to its audiobook and of
  proof-listening a recording against its text.)

  Framework-free (no FMX / VCL / LCL); compiles with Delphi and FPC. No
  file or EPUB handling here: the caller gives the book's words in reading
  order (@link(WhisperSplitText)) and the transcription's words
  (@code(TWhisperTranscription.Words)).

  @bold(The book is the text of record.) The transcript only supplies times;
  its spelling, punctuation and mistakes never reach the reader. Whisper
  misspells names ('Mustafa' for 'Mustapha'), mishears words ('begoaled'),
  drops or repeats a few, writes numbers as digits, and adds what the
  reader says that the book does not hold (a LibriVox preamble, "End of
  ..."). The book may hold what was not read (front matter, a licence, a
  table of contents, a paragraph of a different edition).

  @bold(Nothing relies on markup.) Where the reading starts and ends, and
  which stretches were not read, follows from the alignment itself:
  @orderedList(
    @item(Both sides are cut into tokens: lower case, letters and digits
      only (apostrophes, hyphens, soft hyphens, zero-width characters
      dropped; Latin accents folded, 'Renee' = 'Renee' with an accent;
      ligatures expanded). Numbers become words ('40' = 'forty', '1867' =
      'eighteen sixty seven', '3rd' = 'third'), so one word can give several
      tokens.)
    @item(Anchors: token trigrams that occur exactly once in the book and
      at most @link(ANCHOR_HEARD_MAX) times in the transcript (each place
      it was heard a candidate); of them the longest chain that runs
      forward in both (longest increasing subsequence) is kept, so a
      repeated or misplaced phrase cannot pull the alignment out of order.
      A passage the recording holds twice (War and Peace's LibriVox
      Volume 1: Book 1 Chapter 1 again before Book 2) is anchored at the
      copy that fits between its neighbours; when a trigram had to be heard
      once, such a chapter had no anchor at all and was left untimed
      (TWhisper-35).)
    @item(Between anchors an edit-distance alignment pairs tokens: equal,
      similar (at least half the letters in common), or two against one
      when they spell the same ('on to' = 'onto', 'can not' = 'cannot').
      Dissimilar tokens are never paired.)
    @item(A paired book word takes the time of its transcript word(s).
      Unpaired book words between two timed ones share the time between
      them in proportion to their length - unless that would mean reading
      far faster than the reader does: such a run was NOT SPOKEN (a missing
      paragraph, front matter between a stray match and the text). Text
      before the first or after the last timed word is not spoken either.)
    @item(Where the transcript is silent for @link(WHISPER_ALIGN_SILENCE) or
      more, the book words it lacks go into that silence and are "not
      heard" (@code(wamNotHeard)): the recogniser may have dropped them,
      so they are neither interpolated as heard nor blamed on the
      reader.)
    @item(Text not spoken in book order is looked for among the transcript's
      words that nothing paired with: a footnote the reader reads where it
      is referenced (the EPUB has it at the end), a paragraph another
      edition has elsewhere. Found close together, it is "moved"
      (@code(wamMoved)) and timed where it was spoken.)
    @item(A small cluster of matches cut off on both sides by text that was
      not spoken - Project Gutenberg's header repeating the title the reader
      speaks - is a coincidence: it is taken out and the alignment run
      again, so the title is found where it is really read.)
  )

  Tested on Aladdin (Gutenberg #57, 5261 story words; owner's medium.en
  DTW words): see the README. A 166 000-word book aligns in about a
  second.

  The same comparison checks one spoken line (@link(WhisperCheckLine)):
  line learning, a spoken answer (TWhisper-36). *)
unit Whisper.Align;

{$I Whisper.inc}

interface

uses
  SysUtils, Classes,
  Whisper.Types;

const
  { A pause of the transcript this long (10 ms units: 3 s) or longer is a
    silence: book words that the transcript lacks go there at almost no
    cost, and are wamNotHeard rather than not spoken. Real pauses of a
    reader are shorter; this is where the recogniser dropped speech, or
    music, or a long silence. }
  WHISPER_ALIGN_SILENCE = 3 * WHISPER_TICKS_PER_SECOND;

type
  { Words of a text, in reading order. }
  TWhisperStringArray = array of string;
  { Indexes (WhisperSplitBookWords' map). }
  TWhisperIndexArray = array of Integer;

  { How a book word got its time. }
  TWhisperAlignMatch = (
    { No time: only punctuation, not a word. }
    wamNone,
    { Paired with the same word(s) of the transcript. }
    wamExact,
    { Paired with similar word(s) (a spelling or hearing difference). }
    wamSimilar,
    { Not heard in the transcript, but placed between its timed neighbours
      at a plausible speed (a word the transcript dropped or misheard
      beyond recognition). }
    wamInterpolated,
    { Not spoken: before the first or after the last timed word, or a run
      that could not have been read in the time between its neighbours. }
    wamNotSpoken,
    { Not heard: the transcript has no words at all for a while
      (@code(WHISPER_ALIGN_SILENCE) or more) where these words belong, so
      whether they were spoken is unknown - most often the recogniser
      dropped the rest of a 30 s window. Placed in that time, like
      interpolated words; @code(TWhisperRun.FillGaps) transcribes such
      gaps again. }
    wamNotHeard,
    { Moved: in book order the text was not spoken, but it was found
      spoken somewhere else - a footnote read where it is referenced, a
      paragraph another edition has elsewhere. Timed where it was spoken
      (@code(WordIndex) points there). }
    wamMoved
  );

  { The time of one book word. }
  TWhisperAlignedWord = record
    { Start, 10 ms units (-1 = no time). }
    T0: Int64;
    { End, 10 ms units (-1 = no time). }
    T1: Int64;
    { How the time was found. }
    Match: TWhisperAlignMatch;
    { Index of the (first) transcript word it was paired with (-1 when not
      paired). }
    WordIndex: Integer;
  end;
  { Times of the book words, one per book word. }
  TWhisperAlignedWordArray = array of TWhisperAlignedWord;

  { Figures of an alignment. }
  TWhisperAlignStats = record
    { Book words given. }
    BookWords: Integer;
    { Transcript words given. }
    TranscriptWords: Integer;
    { Anchors (unique trigrams) in the kept chain of the last pass. }
    Anchors: Integer;
    { Book words paired with equal transcript words. }
    Exact: Integer;
    { Book words paired with similar transcript words. }
    Similar: Integer;
    { Book words placed between timed neighbours. }
    Interpolated: Integer;
    { Book words not spoken. }
    NotSpoken: Integer;
    { Book words in a gap of the transcript (wamNotHeard). }
    NotHeard: Integer;
    { Book words found spoken out of book order (wamMoved). }
    Moved: Integer;
    { Book words without a time for being punctuation only. }
    Punctuation: Integer;
    { Reading speed of the timed words, words per second. }
    WordsPerSecond: Double;
    { Small isolated clusters of matches taken out (coincidences). }
    Isolated: Integer;
    { Alignment passes made (1 + one per round of taking clusters out). }
    Passes: Integer;
    { Longest run of interpolated book words. }
    LongestRun: Integer;
    { Index of the first book word of that run (-1 when there is none). }
    LongestRunStart: Integer;
    { The recogniser's habits learned from this book and recording, as
      'book=heard (count)': a book word heard differently in at least half
      of its places (5 or more), each way it was heard at least twice, the
      heard form never a word of the book. The alignment was run again
      with these counting as equal. }
    Learned: TWhisperStringArray;
    { Book words paired through a learned habit (counted in Exact). }
    LearnedWords: Integer;
  end;

  { A stretch of book words of one kind, for reports. }
  TWhisperAlignRegion = record
    { First book word. }
    First: Integer;
    { Last book word. }
    Last: Integer;
    { wamInterpolated, wamNotSpoken, wamNotHeard or wamMoved. }
    Match: TWhisperAlignMatch;
    { Time where the stretch is, 10 ms units: its start for interpolated
      words and words not heard, the end of the timed word before it for
      words not spoken (-1 at the very start). }
    Time: Int64;
  end;
  { Stretches, in book order. }
  TWhisperAlignRegionArray = array of TWhisperAlignRegion;

  { How a word of an expected line was heard (@link(WhisperCheckLine)). }
  TWhisperLineMatch = (
    { Punctuation only ('--', a lone quote): nothing to hear, not counted. }
    wlmNone,
    { Heard as written (numbers and spellings compared as the aligner
      compares them: '40' = 'forty', 'can not' = 'cannot'). }
    wlmExact,
    { Heard a little differently: at least half the letters in common
      ('Mustafa' for 'Mustapha'), or only some of a word's parts. }
    wlmSimilar,
    { Not heard. }
    wlmMissing);
  { One match per word of the line. }
  TWhisperLineMatchArray = array of TWhisperLineMatch;

  { An expected line compared with what was heard: line learning, a spoken
    answer, a sentence read back (TWhisper-36). }
  TWhisperLineCheck = record
    { The line's words (@link(WhisperSplitText) of the expected text). }
    Words: TWhisperStringArray;
    { How each of Words was heard. }
    Matches: TWhisperLineMatchArray;
    { Words heard that the line does not have, in the order heard. }
    Extra: TWhisperStringArray;
    { Words of the line heard as written. }
    Exact: Integer;
    { Words of the line heard a little differently. }
    Similar: Integer;
    { Words of the line not heard. }
    Missing: Integer;
    { 0..1: (Exact + Similar / 2) / the words that can be heard, less a
      quarter of a word for each extra word (never below 0); 0 for a line
      with no words to hear. }
    Score: Double;
  end;

  { One speech of a script - its speaker's words up to the next speaker,
    or one paragraph of a text with no speakers (TWhisper-38). }
  TWhisperScriptLine = record
    { Who speaks it, as the script writes the name ('SIR TOBY'); '' in a
      text with no speakers. }
    Speaker: string;
    { What is spoken, stage directions in [ ] taken out, on one line. }
    Text: string;
    { Its words (@link(WhisperSplitText) of Text). }
    Words: TWhisperStringArray;
    { Index of its first word among all the script's words. }
    FirstWord: Integer;
    { The last ACT / SCENE heading before it ('' when none). }
    Section: string;
  end;
  { The speeches, in order. }
  TWhisperScriptLineArray = array of TWhisperScriptLine;

  { A play's (or any text's) speeches, for @link(TWhisperScriptFollower).
    @link(LoadFromText) reads the layout of Project Gutenberg's plays and
    of a typed script:
    @unorderedList(
      @item(a speaker's name in capitals on its own line, ending with '.'
        or ':' ("SIR TOBY."), the speech on the lines after it up to a
        blank line or the next name; or the name and the speech on one line
        ("OLIVIA. Make me a willow cabin", "Olivia: ..." is not a name -
        capitals only);)
      @item(lines starting with white space (Gutenberg's "Enter ...") and
        everything in [ ] ("[_Aside._]") are stage directions, not spoken;)
      @item(ACT and SCENE headings are kept as each line's Section;)
      @item(a Gutenberg file's header and licence (outside its "*** START"
        and "*** END" lines) are left out;)
      @item(a text without any speaker's name: every paragraph is a line.)
    ) }
  TWhisperScript = class
  private
    { Backing field of @link(Lines). }
    FLines: TWhisperScriptLineArray;
    { Backing field of @link(WordCount). }
    FWordCount: Integer;
  public
    { Reads a script (see the class description); replaces what was read. }
    procedure LoadFromText(const AText: string);
    { The speakers, each once, in the order they first speak. }
    function Speakers: TWhisperStringArray;
    { The line holding script word AWord (-1 when out of range). }
    function LineOfWord(AWord: Integer): Integer;
    { @true when line ALine is spoken by APart: the same name, case
      ignored, or a name that starts with it and a space (a line of 'SIR
      ANDREW AGUECHEEK' is part 'Sir Andrew''s). }
    function IsPart(ALine: Integer; const APart: string): Boolean;
    { The speeches. }
    property Lines: TWhisperScriptLineArray read FLines;
    { All the speeches' words. }
    property WordCount: Integer read FWordCount;
  end;

  { Where @link(TWhisperScriptFollower.Hear) found what was heard. }
  TWhisperFollow = record
    { What was heard is in the script (enough of its words match: half,
      and two exactly when three or more were heard). }
    Found: Boolean;
    { Found away from the reading - before it, or further on than the
      next few speeches (the whole script was searched). }
    Jumped: Boolean;
    { First script line of the match. }
    FirstLine: Integer;
    { Last script line of the match. }
    LastLine: Integer;
    { First script word of the match. }
    FirstWord: Integer;
    { Last script word of the match. }
    LastWord: Integer;
    { Script words of the match heard as written. }
    Exact: Integer;
    { Script words of the match heard a little differently. }
    Similar: Integer;
    { Script words inside the match not heard (passed over). }
    Missing: Integer;
    { Words heard that the script does not have there. }
    Extra: TWhisperStringArray;
    { Whole lines passed over before the match: the first (-1 = none). }
    SkippedFirstLine: Integer;
    { ... and the last. }
    SkippedLastLine: Integer;
    { The match reaches the end of LastLine (its last word, or all but
      one): the reading goes on at the next line. }
    LineDone: Boolean;
  end;

  { Follows a reading of a script: each utterance heard is found near
    where the reading is (a little back, several speeches on), so the
    reader's place is known - lines skipped, lines said again, words
    missed or added - without being told. Words are compared as
    @link(WhisperCheckLine) compares them. The match is a fitting
    alignment: all of what was heard against the stretch of script it
    best fits, a skipped script word or an added heard word costing the
    same. Nothing found near: the whole script is searched (Jumped).
    One thread. }
  TWhisperScriptFollower = class
  private
    { The script (not owned). }
    FScript: TWhisperScript;
    { The script's tokens, word marks and the like (implementation's
      TFollowData). }
    FData: TObject;
    { Backing field of @link(Position): the next script TOKEN expected. }
    FPos: Integer;
    { Finds AText's tokens in script tokens AB0..AB1 (a fitting
      alignment). @returns(@true when the match is good enough.) }
    function Fit(const AHeard: TWhisperStringArray; AB0, AB1: Integer; var AResult: TWhisperFollow): Boolean;
    { First token of script word AWord (the token count past the end). }
    function TokenOfWord(AWord: Integer): Integer;
  public
    { A follower at the start of AScript, which must outlive it (and not
      be loaded again while followed). }
    constructor Create(AScript: TWhisperScript);
    { Frees the token data. }
    destructor Destroy; override;
    { Finds an utterance's text (WhisperTranscribeClip's, a listener's)
      and moves the reading on past it. }
    function Hear(const AText: string): TWhisperFollow;
    { Puts the reading at the start of line ALine (a cue played, a scene
      chosen). }
    procedure MoveTo(ALine: Integer);
    { The line the reading is in (Lines' length at the end). }
    function CurrentLine: Integer;
    { The next ACount words to be said, from the reading on ('' at the
      end): what a prompter says when the reader dries. }
    function NextWords(ACount: Integer): string;
    { Line ALine as heard so far: each word exact, similar or missing (a
      word not reached yet counts as missing), the extra words heard in
      it, the score as WhisperCheckLine's. Best asked when LineDone. }
    function LineCheck(ALine: Integer): TWhisperLineCheck;
    { The script word the reading is at (WordCount at the end). }
    function Position: Integer;
    { The script. }
    property Script: TWhisperScript read FScript;
  end;

{ A word as the aligner compares it, its tokens joined by spaces: lower
  case, letters and digits only, Latin accents folded, ligatures expanded,
  numbers as words ('1867' gives 'eighteen sixty seven'). '' for a word of
  punctuation only. }
function WhisperNormalizeWord(const AWord: string): string;

{ English words of a number ('forty', 'one hundred and five', 'eighteen
  sixty seven' for a year-like 1100..1999), space separated.
  @param(AOrdinal  'fortieth', 'third' instead.) }
function WhisperNumberWords(ANumber: Int64; AOrdinal: Boolean = False): string;

{ Splits a text into words at white space and dashes (em, en and figure
  dashes, which books use without spaces): what @link(WhisperAlignText)
  expects. Punctuation stays with its word. }
function WhisperSplitText(const AText: string): TWhisperStringArray;

{ The words of an EPUB layer (or any word list) as the aligner wants them:
  each word split again with @link(WhisperSplitText) - a book's word can
  hold dashes ('ago' + em dash + 'never' is one word to EpubUnum, two to the
  aligner). AMap[I] is the index of the given word that part I comes
  from. }
function WhisperSplitBookWords(const AWords: TWhisperStringArray; out AMap: TWhisperIndexArray): TWhisperStringArray;

{ The alignment of the parts (@link(WhisperSplitBookWords)) folded back
  onto the ACount given words: a word's time runs from the start of its
  first timed part to the end of its last; its match is that of its first
  timed part (wamNone when no part has a time, the first part's when
  none is a word). }
function WhisperJoinAligned(const AAligned: TWhisperAlignedWordArray; const AMap: TWhisperIndexArray;
  ACount: Integer): TWhisperAlignedWordArray;

{ Aligns ABookWords (the text of record, in reading order) with the
  transcript words AWords. See the unit description.
  @param(AStats  Receives the figures of the alignment.)
  @returns(One entry per book word.) }
function WhisperAlignText(const ABookWords: TWhisperStringArray; const AWords: TWhisperWordArray;
  out AStats: TWhisperAlignStats): TWhisperAlignedWordArray;

{ The stretches of interpolated, not-spoken, not-heard and moved words, at
  least AMinWords long (punctuation-only words inside a stretch count with it). }
function WhisperAlignRegions(const AAligned: TWhisperAlignedWordArray; AMinWords: Integer): TWhisperAlignRegionArray;

{ Name of a match kind ('none', 'exact', 'similar', 'interpolated',
  'not spoken', 'not heard', 'moved'). }
function WhisperAlignMatchName(AMatch: TWhisperAlignMatch): string;

{ Compares an expected line with what was heard (a short clip's text,
  @link(WhisperTranscribeClip) in Whisper.Core): each word of the line is
  exact, similar or missing, and words heard beyond it are extra. Words are
  compared as the aligner compares a book with its recording (tokens,
  numbers as words, similar spellings, two words against one), paired by
  edit distance in order. Framework-free, no model: AHeard can come from
  anywhere.
  @param(AExpected  The line as written.)
  @param(AHeard  What was heard.) }
function WhisperCheckLine(const AExpected, AHeard: string): TWhisperLineCheck;

{ Name of a line match ('none', 'exact', 'similar', 'missing'). }
function WhisperLineMatchName(AMatch: TWhisperLineMatch): string;

implementation

const
  { Words per anchor. }
  ANCHOR_N = 3;
  { A book trigram heard at most this many times in the transcript can be
    an anchor (every place a candidate; the longest in-order chain picks
    one): a passage read twice - a recording's part repeated, a reader's
    retake - still anchors the text. It had to be heard exactly once
    (TWhisper-34 and before): a chapter read twice had no anchors, and at
    the start of the book its whole gap was too big to align
    (MAX_GAP_CELLS), so it was not timed at all. }
  ANCHOR_HEARD_MAX = 3;
  { Largest gap table (book tokens x transcript tokens) aligned token by
    token; a bigger gap (a long stretch with no anchor) is left unpaired. }
  MAX_GAP_CELLS = 4000000;
  { Cost of leaving a token unpaired. }
  COST_GAP = 1.0;
  { Cost of pairing similar (not equal) tokens. }
  COST_SIMILAR = 0.5;
  { Cost of pairing two tokens with one that spells the same. }
  COST_JOIN = 0.1;
  { Least share of letters two tokens must have in common to be similar. }
  MIN_SIMILARITY = 0.5;
  { Trace: pair one with one. }
  STEP_PAIR = 1;
  { Trace: book token left unpaired. }
  STEP_BOOK = 2;
  { Trace: transcript token left unpaired. }
  STEP_TRANSCRIPT = 3;
  { Trace: two book tokens with one transcript token. }
  STEP_JOIN_BOOK = 4;
  { Trace: one book token with two transcript tokens. }
  STEP_JOIN_TRANSCRIPT = 5;
  { Shortest run of unpaired words the speed check applies to (shorter
    runs: contractions, a dropped word, often in no time at all). }
  RATE_MIN_RUN = 4;
  { A run is not spoken when it would need more than this many times the
    reader's own speed ... }
  RATE_FACTOR = 2.5;
  { ... and more than this many words per second in any case. }
  RATE_MIN_LIMIT = 6.0;
  { A cluster of at most this many paired words between text that was not
    spoken is a coincidence. }
  MAX_ISOLATED_PAIRS = 8;
  { At least one side of such a cluster must be this many words not spoken
    (or the start / end of the book). }
  MIN_ISOLATING_RUN = 20;
  { Most alignment passes. }
  MAX_PASSES = 10;
  { A book token is learned when it was paired at least this often ... }
  LEARN_MIN_PAIRED = 5;
  { ... and heard differently in at least this share of those places; ... }
  LEARN_MIN_SHARE = 0.5;
  { ... each way it was heard this often or more is learned. }
  LEARN_MIN_VARIANT = 2;
  { Cost of leaving a book token unpaired where the transcript is silent
    (WHISPER_ALIGN_SILENCE or more): book words that the transcript lacks
    belong in its silences, not somewhere a common word happens to pair. }
  COST_GAP_IN_SILENCE = 0.05;
  { Before the first and after the last anchor only this many book tokens
    per transcript token (plus EDGE_SLACK) next to the anchor can pair:
    text further out could not have been read in that time. }
  EDGE_TOKENS_PER_TOKEN = 3;
  { See EDGE_TOKENS_PER_TOKEN. }
  EDGE_SLACK = 20;
  { Before the first and after the last anchor a pair is kept only in a
    run of this many pairs in a row (book and transcript tokens both next
    to each other), or in a run that reaches the anchor: a spoken title or
    first sentence pairs word after word, while unread front matter next
    to a spoken preamble pairs only scattered common words ('a', 'for',
    'the' of the IDPF Moby-Dick's transcriber's notes with LibriVox's "This
    is a LibriVox recording ... For more information"). }
  EDGE_MIN_RUN = 3;
  { Edge pairs must also chain to the anchor: walking out from it, at most
    this many book tokens skipped between kept pairs. Past a longer skip
    the rest of the edge is front or back matter the reader did not read
    (a Gutenberg licence after "The End" picked "of Moby Dick" out of
    "end of Moby Dick" in the narrator's sign-off). }
  EDGE_MAX_SKIP = 2;
  { Shortest time an interpolated word gets, 10 ms units. A word the
    recogniser dropped between two heard words that touch ('so much the
    more', 'the' not heard) had no time at all - a 10 ms clip on top of
    the next word, which a reader's ClipAt can miss. Such a run now
    shares the two neighbours' time with them, by length. }
  MIN_WORD_TICKS = 8;
  { Names of the match kinds. }
  MATCH_NAMES: array[TWhisperAlignMatch] of string = ('none', 'exact', 'similar', 'interpolated',
    'not spoken', 'not heard', 'moved');
  { Names of the line match kinds. }
  LINE_MATCH_NAMES: array[TWhisperLineMatch] of string = ('none', 'exact', 'similar', 'missing');
  { WhisperCheckLine: score taken off for each word heard beyond the line. }
  LINE_EXTRA_PENALTY = 0.25;
  { Relocation: shortest run of book words not spoken that is looked for
    elsewhere, ... }
  RELOCATE_MIN_WORDS = 4;
  { ... words in a row of the transcript's unpaired stretch it may match, ... }
  RELOCATE_MIN_STRETCH = 4;
  { ... least three-token sequences in common, ... }
  RELOCATE_MIN_HITS = 3;
  { ... and least share of the book run's sequences between the first and
    the last hit that must be found. }
  RELOCATE_MIN_DENSITY = 0.4;
  { Number words 0..19. }
  SMALL_NUMBERS: array[0..19] of string = ('zero', 'one', 'two', 'three', 'four', 'five', 'six',
    'seven', 'eight', 'nine', 'ten', 'eleven', 'twelve', 'thirteen', 'fourteen', 'fifteen', 'sixteen',
    'seventeen', 'eighteen', 'nineteen');
  { Number words of the tens (index 2..9). }
  TENS: array[2..9] of string = ('twenty', 'thirty', 'forty', 'fifty', 'sixty', 'seventy', 'eighty',
    'ninety');
  { Ordinals of the words whose ordinal is not word + 'th'. }
  ORDINAL_FROM: array[0..8] of string = ('one', 'two', 'three', 'five', 'eight', 'nine', 'twelve',
    'zero', 'ninety');
  { The ordinals of ORDINAL_FROM. }
  ORDINAL_TO: array[0..8] of string = ('first', 'second', 'third', 'fifth', 'eighth', 'ninth', 'twelfth',
    'zeroth', 'ninetieth');
  { Latin-1 letters U+00C0..U+00FF folded to ASCII ('' = not a letter). }
  LATIN1_FOLD: array[$C0..$FF] of string = ('a', 'a', 'a', 'a', 'a', 'a', 'ae', 'c', 'e', 'e', 'e', 'e',
    'i', 'i', 'i', 'i', 'd', 'n', 'o', 'o', 'o', 'o', 'o', '', 'o', 'u', 'u', 'u', 'u', 'y', 'th', 'ss',
    'a', 'a', 'a', 'a', 'a', 'a', 'ae', 'c', 'e', 'e', 'e', 'e', 'i', 'i', 'i', 'i', 'd', 'n', 'o', 'o',
    'o', 'o', 'o', '', 'o', 'u', 'u', 'u', 'u', 'y', 'th', 'y');
  { Ligatures U+FB00..U+FB06 expanded. }
  LIGATURES: array[$FB00..$FB06] of string = ('ff', 'fi', 'fl', 'ffi', 'ffl', 'st', 'st');

type
  { Tokens. }
  TNormArray = array of UTF8String;
  { Integer list. }
  TIntArray = array of Integer;
  { Flags. }
  TBoolArray = array of Boolean;

  { A trigram and where it starts. }
  TGram = record
    { The three tokens, space separated. }
    Key: UTF8String;
    { Index of its first token. }
    Pos: Integer;
  end;
  { Trigrams. }
  TGramArray = array of TGram;

  { A book token paired with a transcript token. }
  TPair = record
    { Book token. }
    B: Integer;
    { Transcript token. }
    T: Integer;
    { @true when the two are equal (or join to equal spellings). }
    Exact: Boolean;
  end;
  { Pairs in increasing order. }
  TPairArray = array of TPair;

  { Tokens of one side and the word each comes from. }
  TTokens = record
    { The tokens. }
    Norm: TNormArray;
    { Word index of each token. }
    Word: TIntArray;
    { Tokens used. }
    Count: Integer;
    { Transcript only: the token is the last of its word and the transcript
      is silent after it for WHISPER_ALIGN_SILENCE or more (nil for the
      book). }
    SilenceAfter: TBoolArray;
  end;

function WhisperAlignMatchName(AMatch: TWhisperAlignMatch): string;
begin
  Result := MATCH_NAMES[AMatch];
end;

{ Words below one thousand, appended to AResult. }
procedure AddHundreds(N: Integer; var AResult: string);

  procedure Add(const S: string);
  begin
    if AResult <> '' then
      AResult := AResult + ' ';
    AResult := AResult + S;
  end;

begin
  if N >= 100 then
  begin
    Add(SMALL_NUMBERS[N div 100]);
    Add('hundred');
    N := N mod 100;
    if N > 0 then
      Add('and');
  end;
  if N >= 20 then
  begin
    Add(TENS[N div 10]);
    if N mod 10 > 0 then
      Add(SMALL_NUMBERS[N mod 10]);
  end
  else if N > 0 then
    Add(SMALL_NUMBERS[N]);
end;

function WhisperNumberWords(ANumber: Int64; AOrdinal: Boolean): string;
const
  THOUSAND = 1000;
  MILLION = 1000000;
  BILLION = 1000000000;
  YEAR_FIRST = 1100;
  YEAR_LAST = 1999;
  CENTURY = 100;
var
  Last, Rest: string;
  P, I: Integer;
begin
  Result := '';
  if ANumber < 0 then
    ANumber := -ANumber;
  if ANumber = 0 then
    Result := SMALL_NUMBERS[0]
  else if (ANumber >= YEAR_FIRST) and (ANumber <= YEAR_LAST) and not AOrdinal then
  begin
    // read as a year: 1867 = eighteen sixty seven, 1800 = eighteen hundred
    AddHundreds(Integer(ANumber div CENTURY), Result);
    if ANumber mod CENTURY = 0 then
      Result := Result + ' hundred'
    else
    begin
      if ANumber mod CENTURY < 10 then
        Result := Result + ' oh';   // 1805 = eighteen oh five
      AddHundreds(Integer(ANumber mod CENTURY), Result);
    end;
  end
  else
  begin
    if ANumber >= BILLION then
    begin
      AddHundreds(Integer((ANumber div BILLION) mod THOUSAND), Result);
      Result := Result + ' billion';
    end;
    if (ANumber div MILLION) mod THOUSAND > 0 then
    begin
      AddHundreds(Integer((ANumber div MILLION) mod THOUSAND), Result);
      Result := Result + ' million';
    end;
    if (ANumber div THOUSAND) mod THOUSAND > 0 then
    begin
      AddHundreds(Integer((ANumber div THOUSAND) mod THOUSAND), Result);
      Result := Result + ' thousand';
    end;
    if (ANumber >= THOUSAND) and (ANumber mod THOUSAND > 0) and (ANumber mod THOUSAND < CENTURY) then
      Result := Result + ' and';
    AddHundreds(Integer(ANumber mod THOUSAND), Result);
  end;
  Result := Trim(Result);
  if AOrdinal then
  begin
    P := LastDelimiter(' ', Result);
    Last := Copy(Result, P + 1, MaxInt);
    Rest := Copy(Result, 1, P);
    for I := 0 to High(ORDINAL_FROM) do
      if Last = ORDINAL_FROM[I] then
      begin
        Result := Rest + ORDINAL_TO[I];
        Exit;
      end;
    if (Last <> '') and (Last[Length(Last)] = 'y') then
      Result := Rest + Copy(Last, 1, Length(Last) - 1) + 'ieth'
    else
      Result := Result + 'th';
  end;
end;

{ Decodes the UTF-8 sequence at S[I] (I advanced past it). }
function NextCodePoint(const S: UTF8String; var I: Integer): Cardinal;
var
  L, K, N: Integer;
  B: Byte;
begin
  N := Length(S);
  B := Ord(S[I]);
  if B < $80 then
    L := 1
  else if (B and $E0) = $C0 then
    L := 2
  else if (B and $F0) = $E0 then
    L := 3
  else if (B and $F8) = $F0 then
    L := 4
  else
    L := 1;
  if I + L - 1 > N then
    L := 1;
  if L = 1 then
    Result := B
  else
  begin
    if L = 2 then
      Result := B and $1F
    else if L = 3 then
      Result := B and $0F
    else
      Result := B and $07;
    for K := 1 to L - 1 do
      Result := (Result shl 6) or (Cardinal(Ord(S[I + K])) and $3F);
  end;
  Inc(I, L);
end;

{ Appends code point C to S as UTF-8. }
procedure AppendCodePoint(var S: UTF8String; C: Cardinal);
var
  U: UTF8String;
begin
  if C < $80 then
    U := AnsiChar(C)
  else if C < $800 then
    U := AnsiChar($C0 or (C shr 6)) + AnsiChar($80 or (C and $3F))
  else if C < $10000 then
    U := AnsiChar($E0 or (C shr 12)) + AnsiChar($80 or ((C shr 6) and $3F)) + AnsiChar($80 or (C and $3F))
  else
    U := AnsiChar($F0 or (C shr 18)) + AnsiChar($80 or ((C shr 12) and $3F)) +
      AnsiChar($80 or ((C shr 6) and $3F)) + AnsiChar($80 or (C and $3F));
  S := S + U;
end;

{ The letters and digits of a word, lower case, accents folded, ligatures
  expanded (one string, before numbers are turned into words). }
function Letters(const AWord: string): UTF8String;
var
  S: UTF8String;
  I: Integer;
  C: Cardinal;
begin
  Result := '';
  S := UTF8String(AWord);
  I := 1;
  while I <= Length(S) do
  begin
    C := NextCodePoint(S, I);
    if (C >= Ord('A')) and (C <= Ord('Z')) then
      AppendCodePoint(Result, C + (Ord('a') - Ord('A')))
    else if ((C >= Ord('a')) and (C <= Ord('z'))) or ((C >= Ord('0')) and (C <= Ord('9'))) then
      AppendCodePoint(Result, C)
    else if (C >= Low(LATIN1_FOLD)) and (C <= High(LATIN1_FOLD)) then
      Result := Result + UTF8String(LATIN1_FOLD[C])
    else if (C >= Low(LIGATURES)) and (C <= High(LIGATURES)) then
      Result := Result + UTF8String(LIGATURES[C])
    else if (C = $152) or (C = $153) then
      Result := Result + 'oe'
    else if (C = $141) or (C = $142) then
      Result := Result + 'l'
    else if (C > $FF) and not ((C >= $2000) and (C <= $2BFF)) and not ((C >= $3000) and (C <= $303F)) and
      not ((C >= $FE00) and (C <= $FE0F)) and (C <> $FEFF) and not ((C >= $FF00) and (C <= $FF0F)) then
      AppendCodePoint(Result, C);   // a letter of another script (punctuation blocks excluded)
  end;
end;

{ The value of AWord as a Roman numeral, 0 when it is not one. Counted
  only when unmistakable: upper case, in canonical form (VII, XIV, XXVIII -
  not IIII or VX), 1 .. 3999, punctuation around it ignored; one letter
  only right after a word in capitals (APrev: 'CHAPTER I.'), so the
  pronoun I and the letters stay words. Whisper writes a spoken chapter
  number both ways ("Chapter 5." and "CHAPTER VII." in one book), and
  books print them both ways too. }
function RomanValue(const AWord, APrev: string): Integer;
const
  { The canonical pieces, largest first. }
  VALUES: array[0..12] of Integer = (1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1);
  { Their letters. }
  NUMERALS: array[0..12] of string = ('M', 'CM', 'D', 'CD', 'C', 'XC', 'L', 'XL', 'X', 'IX', 'V', 'IV', 'I');

  { AText without the characters around it that are not ASCII letters. }
  function Core(const AText: string): string;
  var
    A, B: Integer;
  begin
    A := 1;
    B := Length(AText);
    while (A <= B) and not CharInSet(AText[A], ['A'..'Z', 'a'..'z']) do
      Inc(A);
    while (B >= A) and not CharInSet(AText[B], ['A'..'Z', 'a'..'z']) do
      Dec(B);
    Result := Copy(AText, A, B - A + 1);
  end;

var
  S, P, Canonical: string;
  I, K, V, Digit: Integer;
begin
  Result := 0;
  S := Core(AWord);
  if (S = '') or (Length(S) > 15) then
    Exit;
  for I := 1 to Length(S) do
    if not CharInSet(S[I], ['I', 'V', 'X', 'L', 'C', 'D', 'M']) then
      Exit;
  if Length(S) = 1 then
  begin
    // one letter: only after a word in capitals ('CHAPTER I.')
    P := Core(APrev);
    if Length(P) < 2 then
      Exit;
    for I := 1 to Length(P) do
      if not CharInSet(P[I], ['A'..'Z']) then
        Exit;
  end;
  // the value, read leniently ...
  V := 0;
  for I := 1 to Length(S) do
  begin
    case S[I] of
      'I': Digit := 1;
      'V': Digit := 5;
      'X': Digit := 10;
      'L': Digit := 50;
      'C': Digit := 100;
      'D': Digit := 500;
    else
      Digit := 1000;
    end;
    if (I < Length(S)) and (Pos(S[I + 1], 'IVXLCDM') > Pos(S[I], 'IVXLCDM')) then
      Dec(V, Digit)
    else
      Inc(V, Digit);
  end;
  if (V < 1) or (V > 3999) then
    Exit;
  // ... then accepted only when written the canonical way
  Canonical := '';
  K := V;
  for I := 0 to High(VALUES) do
    while K >= VALUES[I] do
    begin
      Canonical := Canonical + NUMERALS[I];
      Dec(K, VALUES[I]);
    end;
  if Canonical = S then
    Result := V;
end;

{ Appends the tokens of one word to ATokens (numbers as words; APrev, the
  word before, tells a lone Roman I after a capitalised word). }
procedure AddTokens(const AWord: string; AWordIndex: Integer; var ATokens: TTokens; const APrev: string = '');

  procedure Add(const S: UTF8String);
  begin
    if S = '' then
      Exit;
    if ATokens.Count >= Length(ATokens.Norm) then
    begin
      SetLength(ATokens.Norm, ATokens.Count * 2 + 64);
      SetLength(ATokens.Word, ATokens.Count * 2 + 64);
    end;
    ATokens.Norm[ATokens.Count] := S;
    ATokens.Word[ATokens.Count] := AWordIndex;
    Inc(ATokens.Count);
  end;

const
  { Longest digit string read as a number (beyond: kept as digits). }
  MAX_DIGITS = 12;
var
  L, Words: UTF8String;
  I, N: Integer;
  Ordinal: Boolean;
  Suffix: UTF8String;
  Value: Int64;
  Roman: Integer;
begin
  L := Letters(AWord);
  if L = '' then
    Exit;
  // a Roman numeral: its number's words ('CHAPTER VII.' = 'chapter seven')
  Roman := RomanValue(AWord, APrev);
  if Roman > 0 then
  begin
    Words := UTF8String(WhisperNumberWords(Roman)) + ' ';
    I := 1;
    while I <= Length(Words) do
    begin
      N := I;
      while Words[I] <> ' ' do
        Inc(I);
      Add(Copy(Words, N, I - N));
      Inc(I);
    end;
    Exit;
  end;
  // digits, optionally an ordinal suffix: a number
  N := 0;
  while (N < Length(L)) and (L[N + 1] >= '0') and (L[N + 1] <= '9') do
    Inc(N);
  Suffix := Copy(L, N + 1, MaxInt);
  Ordinal := (Suffix = 'st') or (Suffix = 'nd') or (Suffix = 'rd') or (Suffix = 'th');
  if (N > 0) and (N <= MAX_DIGITS) and ((Suffix = '') or Ordinal) then
  begin
    Value := StrToInt64(string(Copy(L, 1, N)));
    Words := UTF8String(WhisperNumberWords(Value, Ordinal)) + ' ';
    I := 1;
    while I <= Length(Words) do
    begin
      N := I;
      while Words[I] <> ' ' do
        Inc(I);
      Add(Copy(Words, N, I - N));
      Inc(I);
    end;
  end
  else
    Add(L);
end;

{ The word before AWords[AIndex] ('' for the first). }
function PrevOf(const AWords: TWhisperStringArray; AIndex: Integer): string;
begin
  if AIndex > 0 then
    Result := AWords[AIndex - 1]
  else
    Result := '';
end;

function WhisperNormalizeWord(const AWord: string): string;
var
  T: TTokens;
  I: Integer;
begin
  T.Norm := nil;
  T.Word := nil;
  T.Count := 0;
  AddTokens(AWord, 0, T);
  Result := '';
  for I := 0 to T.Count - 1 do
  begin
    if I > 0 then
      Result := Result + ' ';
    Result := Result + string(T.Norm[I]);
  end;
end;

function WhisperSplitText(const AText: string): TWhisperStringArray;
var
  S, Cur: UTF8String;
  I, J, N: Integer;
  C: Cardinal;
  Sep: Boolean;

  procedure Flush;
  begin
    if Cur <> '' then
    begin
      if N >= Length(Result) then
        SetLength(Result, N * 2 + 64);
      Result[N] := string(Cur);
      Inc(N);
      Cur := '';
    end;
  end;

begin
  Result := nil;
  N := 0;
  Cur := '';
  S := UTF8String(AText);
  I := 1;
  while I <= Length(S) do
  begin
    J := I;
    C := NextCodePoint(S, I);
    // white space (ASCII, no-break, the U+2000 spaces) and dashes
    Sep := (C <= Ord(' ')) or (C = $A0) or ((C >= $2000) and (C <= $200A)) or (C = $2028) or
      (C = $2029) or (C = $202F) or (C = $205F) or (C = $3000) or ((C >= $2012) and (C <= $2015));
    if Sep then
      Flush
    else
      Cur := Cur + Copy(S, J, I - J);
  end;
  Flush;
  SetLength(Result, N);
  if N = 0 then
    Result := nil;
end;

{ Levenshtein distance of two (short) strings, by bytes. }
function Distance(const A, B: UTF8String): Integer;
var
  Prev, Cur: TIntArray;
  I, J, Cost: Integer;
begin
  Prev := nil;
  Cur := nil;
  SetLength(Prev, Length(B) + 1);
  SetLength(Cur, Length(B) + 1);
  for J := 0 to Length(B) do
    Prev[J] := J;
  for I := 1 to Length(A) do
  begin
    Cur[0] := I;
    for J := 1 to Length(B) do
    begin
      if A[I] = B[J] then
        Cost := 0
      else
        Cost := 1;
      Cur[J] := Prev[J - 1] + Cost;
      if Prev[J] + 1 < Cur[J] then
        Cur[J] := Prev[J] + 1;
      if Cur[J - 1] + 1 < Cur[J] then
        Cur[J] := Cur[J - 1] + 1;
    end;
    for J := 0 to Length(B) do
      Prev[J] := Cur[J];
  end;
  Result := Prev[Length(B)];
end;

{ @true when two tokens are similar enough to be the same word misspelt or
  misheard. }
function Similar(const A, B: UTF8String): Boolean;
var
  L: Integer;
begin
  L := Length(A);
  if Length(B) > L then
    L := Length(B);
  Result := (L > 0) and (1 - Distance(A, B) / L >= MIN_SIMILARITY);
end;

{ Sorts trigrams by key (quicksort). }
procedure SortGrams(var A: TGramArray; L, R: Integer);
var
  I, J: Integer;
  P: UTF8String;
  T: TGram;
begin
  while L < R do
  begin
    I := L;
    J := R;
    P := A[(L + R) div 2].Key;
    repeat
      while A[I].Key < P do
        Inc(I);
      while A[J].Key > P do
        Dec(J);
      if I <= J then
      begin
        T := A[I];
        A[I] := A[J];
        A[J] := T;
        Inc(I);
        Dec(J);
      end;
    until I > J;
    if J - L < R - I then
    begin
      SortGrams(A, L, J);
      L := I;
    end
    else
    begin
      SortGrams(A, I, R);
      R := J;
    end;
  end;
end;

{ Sorts pairs by book position (quicksort; positions are unique). }
procedure SortPairs(var A: TPairArray; L, R: Integer);
var
  I, J: Integer;
  T, P: TPair;

  { X sorts before Y: by book token, and of two with the same book token
    the later transcript token first - the longest increasing chain on the
    transcript (FindAnchors) then takes at most one of them. }
  function Before(const X, Y: TPair): Boolean;
  begin
    Result := (X.B < Y.B) or ((X.B = Y.B) and (X.T > Y.T));
  end;

begin
  while L < R do
  begin
    I := L;
    J := R;
    P := A[(L + R) div 2];
    repeat
      while Before(A[I], P) do
        Inc(I);
      while Before(P, A[J]) do
        Dec(J);
      if I <= J then
      begin
        T := A[I];
        A[I] := A[J];
        A[J] := T;
        Inc(I);
        Dec(J);
      end;
    until I > J;
    if J - L < R - I then
    begin
      SortPairs(A, L, J);
      L := I;
    end
    else
    begin
      SortPairs(A, I, R);
      R := J;
    end;
  end;
end;

{ The trigrams of the first ACount tokens that occur at most AMax times
  (every occurrence of each), sorted by key: AMax 1 = the unique ones. }
function GramsUpTo(const ANorm: TNormArray; ACount, AMax: Integer): TGramArray;
var
  All: TGramArray;
  I, J, K, N: Integer;
begin
  Result := nil;
  All := nil;
  if ACount < ANCHOR_N then
    Exit;
  SetLength(All, ACount - ANCHOR_N + 1);
  for I := 0 to High(All) do
  begin
    All[I].Key := ANorm[I];
    for J := 1 to ANCHOR_N - 1 do
      All[I].Key := All[I].Key + ' ' + ANorm[I + J];
    All[I].Pos := I;
  end;
  SortGrams(All, 0, High(All));
  SetLength(Result, Length(All));
  N := 0;
  I := 0;
  while I <= High(All) do
  begin
    J := I;
    while (J < High(All)) and (All[J + 1].Key = All[I].Key) do
      Inc(J);
    if J - I + 1 <= AMax then
      for K := I to J do
      begin
        Result[N] := All[K];
        Inc(N);
      end;
    I := J + 1;
  end;
  SetLength(Result, N);
end;

{ The anchors: trigrams once in the book and at most ANCHOR_HEARD_MAX
  times in the transcript (a candidate for each place heard), the longest
  chain increasing in both, as token pairs (every token of each kept
  trigram). }
function FindAnchors(const AB, AT: TTokens; out AAnchorCount: Integer): TPairArray;
var
  GB, GT: TGramArray;
  Cand: TPairArray;
  I, J, J2, N, Lo, Hi, Mid, Len, K, LastB, LastT: Integer;
  TailIdx, Prev, Chain: TIntArray;
begin
  Result := nil;
  AAnchorCount := 0;
  GB := GramsUpTo(AB.Norm, AB.Count, 1);
  GT := GramsUpTo(AT.Norm, AT.Count, ANCHOR_HEARD_MAX);
  Cand := nil;
  SetLength(Cand, Length(GB) * ANCHOR_HEARD_MAX);
  N := 0;
  I := 0;
  J := 0;
  while (I <= High(GB)) and (J <= High(GT)) do
    if GB[I].Key < GT[J].Key then
      Inc(I)
    else if GB[I].Key > GT[J].Key then
      Inc(J)
    else
    begin
      // every place the transcript has it (GT is sorted by key: they are
      // next to each other)
      J2 := J;
      while (J2 <= High(GT)) and (GT[J2].Key = GB[I].Key) do
      begin
        Cand[N].B := GB[I].Pos;
        Cand[N].T := GT[J2].Pos;
        Cand[N].Exact := True;
        Inc(N);
        Inc(J2);
      end;
      Inc(I);
      J := J2;
    end;
  SetLength(Cand, N);
  if N = 0 then
    Exit;
  SortPairs(Cand, 0, N - 1);
  // longest increasing subsequence on T
  TailIdx := nil;
  Prev := nil;
  SetLength(TailIdx, N);
  SetLength(Prev, N);
  Len := 0;
  for I := 0 to N - 1 do
  begin
    Lo := 0;
    Hi := Len;
    while Lo < Hi do
    begin
      Mid := (Lo + Hi) div 2;
      if Cand[TailIdx[Mid]].T < Cand[I].T then
        Lo := Mid + 1
      else
        Hi := Mid;
    end;
    if Lo > 0 then
      Prev[I] := TailIdx[Lo - 1]
    else
      Prev[I] := -1;
    TailIdx[Lo] := I;
    if Lo = Len then
      Inc(Len);
  end;
  Chain := nil;
  SetLength(Chain, Len);
  K := TailIdx[Len - 1];
  for I := Len - 1 downto 0 do
  begin
    Chain[I] := K;
    K := Prev[K];
  end;
  AAnchorCount := Len;
  SetLength(Result, Len * ANCHOR_N);
  N := 0;
  LastB := -1;
  LastT := -1;
  for I := 0 to Len - 1 do
    for J := 0 to ANCHOR_N - 1 do
      if (Cand[Chain[I]].B + J > LastB) and (Cand[Chain[I]].T + J > LastT) then
      begin
        Result[N].B := Cand[Chain[I]].B + J;
        Result[N].T := Cand[Chain[I]].T + J;
        Result[N].Exact := True;
        LastB := Result[N].B;
        LastT := Result[N].T;
        Inc(N);
      end;
  SetLength(Result, N);
end;

{ Appends a pair to APairs. }
procedure AddPair(var APairs: TPairArray; var ACount: Integer; AB, AT: Integer; AExact: Boolean);
begin
  if ACount >= Length(APairs) then
    SetLength(APairs, ACount * 2 + 64);
  APairs[ACount].B := AB;
  APairs[ACount].T := AT;
  APairs[ACount].Exact := AExact;
  Inc(ACount);
end;

{ Pairs the tokens of one gap (book B0..B1, transcript T0..T1, inclusive;
  either may be empty) by edit distance, appending to APairs.
  @param(APreferLate  On a tie, pair the later book tokens (the gap before
    the first anchor: the title the reader speaks is the one next to the
    text, not a copy in front matter); else the earlier ones.) }
procedure AlignGap(const AB, AT: TTokens; B0, B1, T0, T1: Integer; APreferLate: Boolean;
  var APairs: TPairArray; var ACount: Integer);
var
  NB, NT, I, J, W, NTmp: Integer;
  Row2, Row1, Cur: array of Double;
  Trace: array of Byte;
  C, D: Double;
  Tmp: TPairArray;
  Step: Byte;
begin
  NB := B1 - B0 + 1;
  NT := T1 - T0 + 1;
  if (NB <= 0) or (NT <= 0) or (Int64(NB + 1) * (NT + 1) > MAX_GAP_CELLS) then
    Exit;
  W := NT + 1;
  Row2 := nil;
  Row1 := nil;
  Cur := nil;
  Trace := nil;
  SetLength(Row2, W);
  SetLength(Row1, W);
  SetLength(Cur, W);
  SetLength(Trace, (NB + 1) * W);
  for J := 0 to NT do
  begin
    Row1[J] := J * COST_GAP;
    Row2[J] := 0;
    Trace[J] := STEP_TRANSCRIPT;
  end;
  for I := 1 to NB do
  begin
    // book tokens before the gap's first transcript token: in a silence
    // when the token before the gap is followed by one
    if (T0 > 0) and (AT.SilenceAfter <> nil) and AT.SilenceAfter[T0 - 1] then
      Cur[0] := Row1[0] + COST_GAP_IN_SILENCE
    else
      Cur[0] := Row1[0] + COST_GAP;
    Trace[I * W] := STEP_BOOK;
    for J := 1 to NT do
    begin
      if (AT.SilenceAfter <> nil) and AT.SilenceAfter[T0 + J - 1] then
        C := Row1[J] + COST_GAP_IN_SILENCE
      else
        C := Row1[J] + COST_GAP;
      Step := STEP_BOOK;
      D := Cur[J - 1] + COST_GAP;
      if (D < C) or (APreferLate and (D = C)) then
      begin
        C := D;
        Step := STEP_TRANSCRIPT;
      end;
      // two book tokens spelling one transcript token ('on to' = 'onto')
      if (I >= 2) and (AB.Norm[B0 + I - 2] + AB.Norm[B0 + I - 1] = AT.Norm[T0 + J - 1]) then
      begin
        D := Row2[J - 1] + COST_JOIN;
        if D <= C then
        begin
          C := D;
          Step := STEP_JOIN_BOOK;
        end;
      end;
      // one book token spelt as two transcript tokens
      if (J >= 2) and (AB.Norm[B0 + I - 1] = AT.Norm[T0 + J - 2] + AT.Norm[T0 + J - 1]) then
      begin
        D := Row1[J - 2] + COST_JOIN;
        if D <= C then
        begin
          C := D;
          Step := STEP_JOIN_TRANSCRIPT;
        end;
      end;
      if AB.Norm[B0 + I - 1] = AT.Norm[T0 + J - 1] then
        D := Row1[J - 1]
      else if Similar(AB.Norm[B0 + I - 1], AT.Norm[T0 + J - 1]) then
        D := Row1[J - 1] + COST_SIMILAR
      else
        D := C + 1;
      if D <= C then
      begin
        C := D;
        Step := STEP_PAIR;
      end;
      Cur[J] := C;
      Trace[I * W + J] := Step;
    end;
    for J := 0 to NT do
    begin
      Row2[J] := Row1[J];
      Row1[J] := Cur[J];
    end;
  end;
  // backtrack (pairs come out last first)
  Tmp := nil;
  NTmp := 0;
  I := NB;
  J := NT;
  while (I > 0) and (J > 0) do
    case Trace[I * W + J] of
      STEP_PAIR:
        begin
          AddPair(Tmp, NTmp, B0 + I - 1, T0 + J - 1, AB.Norm[B0 + I - 1] = AT.Norm[T0 + J - 1]);
          Dec(I);
          Dec(J);
        end;
      STEP_JOIN_BOOK:
        begin
          AddPair(Tmp, NTmp, B0 + I - 1, T0 + J - 1, True);
          AddPair(Tmp, NTmp, B0 + I - 2, T0 + J - 1, True);
          Dec(I, 2);
          Dec(J);
        end;
      STEP_JOIN_TRANSCRIPT:
        begin
          AddPair(Tmp, NTmp, B0 + I - 1, T0 + J - 1, True);
          AddPair(Tmp, NTmp, B0 + I - 1, T0 + J - 2, True);
          Dec(I);
          Dec(J, 2);
        end;
      STEP_BOOK:
        Dec(I);
    else
      Dec(J);
    end;
  for I := NTmp - 1 downto 0 do
    AddPair(APairs, ACount, Tmp[I].B, Tmp[I].T, Tmp[I].Exact);
end;

{ Pairs of an edge gap (AlignGap's output APairs[AFrom..ACount-1]) that
  are kept: runs of EDGE_MIN_RUN pairs in a row, or a run reaching the
  anchor at book token AAnchorB / transcript token AAnchorT (the token
  just after the gap before the first anchor, or just before the gap
  after the last). Of those, only the pairs chained to the anchor (no
  more than EDGE_MAX_SKIP book tokens skipped between neighbours) stay.
  The others are dropped (ACount shrinks). }
procedure KeepEdgeRuns(var APairs: TPairArray; AFrom: Integer; var ACount: Integer; AAnchorB, AAnchorT: Integer);
var
  I, J, K, N: Integer;
  Keep: Boolean;
begin
  N := AFrom;
  I := AFrom;
  while I < ACount do
  begin
    // the run from I: book and transcript tokens next to each other (a
    // two-for-one join repeats one side)
    J := I;
    while (J + 1 < ACount) and (APairs[J + 1].B - APairs[J].B in [0, 1]) and
      (APairs[J + 1].T - APairs[J].T in [0, 1]) do
      Inc(J);
    Keep := (J - I + 1 >= EDGE_MIN_RUN) or
      ((APairs[J].B + 1 = AAnchorB) and (APairs[J].T + 1 = AAnchorT)) or
      ((APairs[I].B - 1 = AAnchorB) and (APairs[I].T - 1 = AAnchorT));
    if Keep then
      for K := I to J do
      begin
        APairs[N] := APairs[K];
        Inc(N);
      end;
    I := J + 1;
  end;
  ACount := N;
  // chain to the anchor, walking outward from it
  if (ACount > AFrom) and (APairs[AFrom].B > AAnchorB) then
  begin
    // after the last anchor: forwards
    K := AAnchorB;
    N := AFrom;
    while (N < ACount) and (APairs[N].B - K <= EDGE_MAX_SKIP + 1) do
    begin
      K := APairs[N].B;
      Inc(N);
    end;
    ACount := N;
  end
  else if ACount > AFrom then
  begin
    // before the first anchor: backwards, then the kept tail moved down
    K := AAnchorB;
    N := ACount - 1;
    while (N >= AFrom) and (K - APairs[N].B <= EDGE_MAX_SKIP + 1) do
    begin
      K := APairs[N].B;
      Dec(N);
    end;
    J := AFrom;
    for I := N + 1 to ACount - 1 do
    begin
      APairs[J] := APairs[I];
      Inc(J);
    end;
    ACount := J;
  end;
end;

{ The token pairs of one alignment pass: anchors, and the gaps before,
  between and after them. }
function PairTokens(const AB, AT: TTokens; out AAnchorCount: Integer): TPairArray;
var
  Anchors: TPairArray;
  N, I, PB, PT, Edge, Before: Integer;
begin
  Anchors := FindAnchors(AB, AT, AAnchorCount);
  Result := nil;
  N := 0;
  PB := -1;
  PT := -1;
  for I := 0 to Length(Anchors) do
  begin
    if (I = 0) and (Length(Anchors) > 0) then
    begin
      // before the first anchor: only the book text just before it
      Edge := Anchors[0].B - (Anchors[0].T * EDGE_TOKENS_PER_TOKEN + EDGE_SLACK);
      if Edge < 0 then
        Edge := 0;
      Before := N;
      AlignGap(AB, AT, Edge, Anchors[0].B - 1, 0, Anchors[0].T - 1, True, Result, N);
      KeepEdgeRuns(Result, Before, N, Anchors[0].B, Anchors[0].T);
    end
    else if I < Length(Anchors) then
      AlignGap(AB, AT, PB + 1, Anchors[I].B - 1, PT + 1, Anchors[I].T - 1, False, Result, N)
    else if Length(Anchors) > 0 then
    begin
      // after the last anchor: only the book text just after it
      Edge := PB + (AT.Count - 1 - PT) * EDGE_TOKENS_PER_TOKEN + EDGE_SLACK;
      if Edge > AB.Count - 1 then
        Edge := AB.Count - 1;
      Before := N;
      AlignGap(AB, AT, PB + 1, Edge, PT + 1, AT.Count - 1, False, Result, N);
      KeepEdgeRuns(Result, Before, N, PB, PT);
    end
    else
      AlignGap(AB, AT, 0, AB.Count - 1, 0, AT.Count - 1, False, Result, N);
    if I < Length(Anchors) then
    begin
      AddPair(Result, N, Anchors[I].B, Anchors[I].T, True);
      PB := Anchors[I].B;
      PT := Anchors[I].T;
    end;
  end;
  SetLength(Result, N);
end;

{ Length used to share time among words: letters and digits plus one. }
function WordWeight(const AWord: string): Integer;
begin
  Result := Length(Letters(AWord)) + 1;
end;

{ Words of AAligned with less than MIN_WORD_TICKS of time get some (DTW
  gives a short word such as 'see' no length, at the start of the next
  word: a 10 ms clip on top of it). The time comes first from silence
  before the word, then from the next word when that is long enough;
  words are only touched where their times run in book order. }
procedure GiveShortWordsRoom(var AAligned: TWhisperAlignedWordArray);
var
  I, Need: Integer;
  Prev: Int64;
begin
  for I := 0 to High(AAligned) do
  begin
    if (AAligned[I].T0 < 0) or (AAligned[I].T1 - AAligned[I].T0 >= MIN_WORD_TICKS) then
      Continue;
    // not past the next word's start
    if (I < High(AAligned)) and (AAligned[I + 1].T0 >= AAligned[I].T0) and
      (AAligned[I].T1 > AAligned[I + 1].T0) then
      AAligned[I].T1 := AAligned[I + 1].T0;
    // silence before it
    if (I > 0) and (AAligned[I - 1].T1 >= 0) and (AAligned[I - 1].T1 <= AAligned[I].T0) then
      Prev := AAligned[I - 1].T1
    else
      Prev := AAligned[I].T0;
    Need := MIN_WORD_TICKS - (AAligned[I].T1 - AAligned[I].T0);
    if Need > 0 then
    begin
      if AAligned[I].T0 - Need > Prev then
        AAligned[I].T0 := AAligned[I].T0 - Need
      else
        AAligned[I].T0 := Prev;
    end;
    // then the next word, when it can spare it
    Need := MIN_WORD_TICKS - (AAligned[I].T1 - AAligned[I].T0);
    if (Need > 0) and (I < High(AAligned)) and (AAligned[I + 1].T0 = AAligned[I].T1) and
      (AAligned[I + 1].T1 - AAligned[I + 1].T0 >= MIN_WORD_TICKS + Need) then
    begin
      Inc(AAligned[I].T1, Need);
      Inc(AAligned[I + 1].T0, Need);
    end;
  end;
end;

{ One alignment pass over the book words not in AExcluded: fills AResult
  (every word) and returns the number of clusters it took out (marked in
  AExcluded for the next pass). }
function AlignPass(const ABookWords: TWhisperStringArray; const AWords: TWhisperWordArray;
  const ATrans: TTokens; var AExcluded: TBoolArray; var AResult: TWhisperAlignedWordArray;
  var AStats: TWhisperAlignStats; ACounts: TStringList): Integer;
var
  BT: TTokens;
  Pairs: TPairArray;
  I, J, K, TW, Left, Right, Run, Paired, LeftRun, RightRun, First, Last: Integer;
  AllExact: TBoolArray;
  Total, Acc, Span, Rate, Limit: Double;
  FirstTime, LastTime: Int64;
  Timed, Unheard, LeftIsolating, RightIsolating: Boolean;
begin
  Result := 0;
  for I := 0 to High(AResult) do
  begin
    AResult[I].T0 := -1;
    AResult[I].T1 := -1;
    AResult[I].Match := wamNone;
    AResult[I].WordIndex := -1;
  end;
  // book tokens of the words still in play
  BT.Norm := nil;
  BT.Word := nil;
  BT.Count := 0;
  BT.SilenceAfter := nil;
  for I := 0 to High(ABookWords) do
    if not AExcluded[I] then
      AddTokens(ABookWords[I], I, BT, PrevOf(ABookWords, I));
  Pairs := PairTokens(BT, ATrans, AStats.Anchors);
  // book token / heard token pairs, for learning the recogniser's habits
  if ACounts <> nil then
  begin
    ACounts.Clear;
    for I := 0 to High(Pairs) do
      if (not Pairs[I].Exact) or (BT.Norm[Pairs[I].B] = ATrans.Norm[Pairs[I].T]) then
      begin
        J := ACounts.IndexOf(string(BT.Norm[Pairs[I].B]) + #9 + string(ATrans.Norm[Pairs[I].T]));
        if J < 0 then
          ACounts.AddObject(string(BT.Norm[Pairs[I].B]) + #9 + string(ATrans.Norm[Pairs[I].T]), TObject(1))
        else
          ACounts.Objects[J] := TObject(NativeInt(ACounts.Objects[J]) + 1);
      end;
  end;

  // a paired word spans its transcript words
  AllExact := nil;
  SetLength(AllExact, Length(ABookWords));
  for I := 0 to High(AllExact) do
    AllExact[I] := True;
  for I := 0 to High(Pairs) do
  begin
    J := BT.Word[Pairs[I].B];
    TW := ATrans.Word[Pairs[I].T];
    if AResult[J].WordIndex < 0 then
    begin
      AResult[J].WordIndex := TW;
      AResult[J].T0 := AWords[TW].T0;
      AResult[J].T1 := AWords[TW].T1;
    end
    else
    begin
      if AWords[TW].T0 < AResult[J].T0 then
        AResult[J].T0 := AWords[TW].T0;
      if AWords[TW].T1 > AResult[J].T1 then
        AResult[J].T1 := AWords[TW].T1;
    end;
    if not Pairs[I].Exact then
      AllExact[J] := False;
  end;
  for I := 0 to High(AResult) do
    if AResult[I].WordIndex >= 0 then
    begin
      if AllExact[I] then
        AResult[I].Match := wamExact
      else
        AResult[I].Match := wamSimilar;
    end;
  // consecutive book words on one transcript word ('to night' on
  // 'tonight') share its time by length
  I := 0;
  while I <= High(AResult) do
  begin
    J := I;
    if AResult[I].WordIndex >= 0 then
      while (J < High(AResult)) and (AResult[J + 1].WordIndex = AResult[I].WordIndex) and
        (AResult[J + 1].T0 = AResult[I].T0) and (AResult[J + 1].T1 = AResult[I].T1) do
        Inc(J);
    if J > I then
    begin
      Total := 0;
      for K := I to J do
        Total := Total + WordWeight(ABookWords[K]);
      Acc := AResult[I].T0;
      Span := AResult[I].T1 - AResult[I].T0;
      for K := I to J do
      begin
        AResult[K].T0 := Round(Acc);
        Acc := Acc + Span * WordWeight(ABookWords[K]) / Total;
        AResult[K].T1 := Round(Acc);
      end;
    end;
    I := J + 1;
  end;

  // the reader's speed
  Paired := 0;
  FirstTime := -1;
  LastTime := -1;
  for I := 0 to High(AResult) do
    if AResult[I].WordIndex >= 0 then
    begin
      Inc(Paired);
      if FirstTime < 0 then
        FirstTime := AResult[I].T0;
      LastTime := AResult[I].T1;
    end;
  if (Paired > 1) and (LastTime > FirstTime) then
    AStats.WordsPerSecond := Paired * WHISPER_TICKS_PER_SECOND / (LastTime - FirstTime)
  else
    AStats.WordsPerSecond := 0;
  Limit := AStats.WordsPerSecond * RATE_FACTOR;
  if Limit < RATE_MIN_LIMIT then
    Limit := RATE_MIN_LIMIT;

  // unpaired runs: interpolated, or not spoken
  I := 0;
  while I <= High(AResult) do
  begin
    if AResult[I].WordIndex >= 0 then
    begin
      Inc(I);
      Continue;
    end;
    Left := I - 1;
    Right := I;
    while (Right <= High(AResult)) and (AResult[Right].WordIndex < 0) do
      Inc(Right);
    Timed := (Left >= 0) and (Right <= High(AResult));
    Unheard := False;
    Span := 0;
    if Timed then
    begin
      Run := Right - Left - 1;
      Span := AResult[Right].T0 - AResult[Left].T1;
      if Span < 0 then
        Span := 0;
      Rate := Run * WHISPER_TICKS_PER_SECOND / (Span + 1);
      Timed := (Run < RATE_MIN_RUN) or (Rate <= Limit);
      // the transcript is silent there: no word of it starts in between
      if Span >= WHISPER_ALIGN_SILENCE then
      begin
        Unheard := True;
        for K := AResult[Left].WordIndex + 1 to AResult[Right].WordIndex - 1 do
          if (AWords[K].T0 >= AResult[Left].T1) and (AWords[K].T0 < AResult[Right].T0) then
          begin
            Unheard := False;
            Break;
          end;
        if Unheard then
          Timed := True;
      end;
    end;
    if Timed and not Unheard and (Span < (Right - Left - 1) * MIN_WORD_TICKS) and
      (AResult[Right].T1 - AResult[Left].T0 >= (Right - Left + 1) * MIN_WORD_TICKS) then
    begin
      // no room between the heard words: the dropped words were said
      // inside their time - share it out, neighbours included, by length
      Total := 0;
      for K := Left to Right do
        Total := Total + WordWeight(ABookWords[K]);
      Span := AResult[Right].T1 - AResult[Left].T0;
      Acc := AResult[Left].T0;
      for K := Left to Right do
      begin
        if K > Left then
          AResult[K].T0 := Round(Acc);
        Acc := Acc + Span * WordWeight(ABookWords[K]) / Total;
        if K < Right then
          AResult[K].T1 := Round(Acc);
        if (K > Left) and (K < Right) then
        begin
          if Letters(ABookWords[K]) = '' then
            AResult[K].Match := wamNone
          else
            AResult[K].Match := wamInterpolated;
        end;
      end;
    end
    else if Timed then
    begin
      Total := 0;
      for K := Left + 1 to Right - 1 do
        Total := Total + WordWeight(ABookWords[K]);
      Acc := AResult[Left].T1;
      for K := Left + 1 to Right - 1 do
      begin
        AResult[K].T0 := Round(Acc);
        Acc := Acc + Span * WordWeight(ABookWords[K]) / Total;
        AResult[K].T1 := Round(Acc);
        if Letters(ABookWords[K]) = '' then
          AResult[K].Match := wamNone
        else if Unheard then
          AResult[K].Match := wamNotHeard
        else
          AResult[K].Match := wamInterpolated;
      end;
    end
    else
      for K := I to Right - 1 do
        AResult[K].Match := wamNotSpoken;
    I := Right;
  end;
  GiveShortWordsRoom(AResult);
  for I := 0 to High(AResult) do
    if AExcluded[I] then
    begin
      AResult[I].Match := wamNotSpoken;
      AResult[I].T0 := -1;
      AResult[I].T1 := -1;
      AResult[I].WordIndex := -1;
    end;

  // small clusters of matches cut off by text not spoken: coincidences
  I := 0;
  while I <= High(AResult) do
  begin
    if AResult[I].Match = wamNotSpoken then
    begin
      Inc(I);
      Continue;
    end;
    First := I;
    Last := I;
    Paired := 0;
    while (Last <= High(AResult)) and (AResult[Last].Match <> wamNotSpoken) do
    begin
      if AResult[Last].WordIndex >= 0 then
        Inc(Paired);
      Inc(Last);
    end;
    Dec(Last);
    LeftRun := 0;
    K := First - 1;
    while (K >= 0) and (AResult[K].Match = wamNotSpoken) do
    begin
      Inc(LeftRun);
      Dec(K);
    end;
    LeftIsolating := (First = 0) or (LeftRun > 0);
    if K < 0 then
      LeftRun := MaxInt;   // the start of the book
    RightRun := 0;
    K := Last + 1;
    while (K <= High(AResult)) and (AResult[K].Match = wamNotSpoken) do
    begin
      Inc(RightRun);
      Inc(K);
    end;
    RightIsolating := (Last = High(AResult)) or (RightRun > 0);
    if K > High(AResult) then
      RightRun := MaxInt;  // the end of the book
    if (Paired <= MAX_ISOLATED_PAIRS) and LeftIsolating and RightIsolating and
      ((LeftRun >= MIN_ISOLATING_RUN) or (RightRun >= MIN_ISOLATING_RUN)) and
      not ((LeftRun = MaxInt) and (RightRun = MaxInt)) then
    begin
      for K := First to Last do
        AExcluded[K] := True;
      Inc(Result);
    end;
    I := Last + 1;
  end;
end;

{ Adds AN to the count of AKey in the sorted list AList. }
procedure AddCount(AList: TStringList; const AKey: string; AN: Integer);
var
  J: Integer;
begin
  J := AList.IndexOf(AKey);
  if J < 0 then
    AList.AddObject(AKey, TObject(NativeInt(AN)))
  else
    AList.Objects[J] := TObject(NativeInt(AList.Objects[J]) + AN);
end;

{ Count of AKey in the sorted list AList (0 if absent). }
function CountOf(AList: TStringList; const AKey: string): Integer;
var
  J: Integer;
begin
  J := AList.IndexOf(AKey);
  if J < 0 then
    Result := 0
  else
    Result := Integer(NativeInt(AList.Objects[J]));
end;

{ From ACounts ('book' #9 'heard' with counts, the last pass's pairs)
  learns the recogniser's habits: a book token paired LEARN_MIN_PAIRED
  times or more and heard differently in at least LEARN_MIN_SHARE of them;
  each way it was heard LEARN_MIN_VARIANT times or more, unless that form
  is a token of the book itself (then the difference may be the reader's)
  or is heard for two book tokens. AMap (sorted) gets the heard forms, each
  with its book token in AMapBook at the index in Objects. }
procedure LearnHabits(const ABookWords: TWhisperStringArray; ACounts, AMap, AMapBook: TStringList;
  var AStats: TWhisperAlignStats);
var
  I, K, N, P: Integer;
  B, Heard: string;
  Toks: TTokens;
  BookSet, Paired, Other, Ambiguous, Shown: TStringList;
begin
  AMap.Clear;
  AMapBook.Clear;
  Toks.Norm := nil;
  Toks.Word := nil;
  Toks.Count := 0;
  Toks.SilenceAfter := nil;
  for I := 0 to High(ABookWords) do
    AddTokens(ABookWords[I], I, Toks, PrevOf(ABookWords, I));
  BookSet := TStringList.Create;
  Paired := TStringList.Create;
  Other := TStringList.Create;
  Ambiguous := TStringList.Create;
  Shown := TStringList.Create;
  try
    BookSet.Sorted := True;
    BookSet.Duplicates := dupIgnore;
    Paired.Sorted := True;
    Other.Sorted := True;
    Ambiguous.Sorted := True;
    Ambiguous.Duplicates := dupIgnore;
    for I := 0 to Toks.Count - 1 do
      BookSet.Add(string(Toks.Norm[I]));
    for I := 0 to ACounts.Count - 1 do
    begin
      P := Pos(#9, ACounts[I]);
      B := Copy(ACounts[I], 1, P - 1);
      Heard := Copy(ACounts[I], P + 1, MaxInt);
      N := Integer(NativeInt(ACounts.Objects[I]));
      AddCount(Paired, B, N);
      if Heard <> B then
        AddCount(Other, B, N);
    end;
    for I := 0 to ACounts.Count - 1 do
    begin
      P := Pos(#9, ACounts[I]);
      B := Copy(ACounts[I], 1, P - 1);
      Heard := Copy(ACounts[I], P + 1, MaxInt);
      N := Integer(NativeInt(ACounts.Objects[I]));
      if (Heard = B) or (N < LEARN_MIN_VARIANT) or (BookSet.IndexOf(Heard) >= 0) or
        (CountOf(Paired, B) < LEARN_MIN_PAIRED) or (CountOf(Other, B) < LEARN_MIN_SHARE * CountOf(Paired, B)) then
        Continue;
      K := AMap.IndexOf(Heard);
      if K >= 0 then
        Ambiguous.Add(Heard)
      else
      begin
        AMapBook.Add(B);
        AMap.AddObject(Heard, TObject(NativeInt(AMapBook.Count - 1)));
        Shown.Add(Format('%s=%s (%d)', [B, Heard, N]));
      end;
    end;
    for I := 0 to Ambiguous.Count - 1 do
    begin
      K := AMap.IndexOf(Ambiguous[I]);
      if K >= 0 then
        AMap.Delete(K);
    end;
    AStats.Learned := nil;
    for I := 0 to Shown.Count - 1 do
    begin
      P := Pos('=', Shown[I]);
      Heard := Copy(Shown[I], P + 1, Pos(' (', Shown[I]) - P - 1);
      if Ambiguous.IndexOf(Heard) < 0 then
      begin
        SetLength(AStats.Learned, Length(AStats.Learned) + 1);
        AStats.Learned[High(AStats.Learned)] := Shown[I];
      end;
    end;
  finally
    Shown.Free;
    Ambiguous.Free;
    Other.Free;
    Paired.Free;
    BookSet.Free;
  end;
end;

{ The relocation pass: each run of book words not spoken (RELOCATE_MIN_WORDS
  or more) is looked for among the stretches of transcript words no book
  word paired with; where enough of its three-token sequences are found
  close together, the run (between its first and last hit) is aligned with
  that stretch and becomes wamMoved, timed where it was spoken. }
procedure Relocate(const ABookWords: TWhisperStringArray; const AWords: TWhisperWordArray;
  const ATrans: TTokens; var AResult: TWhisperAlignedWordArray);
var
  BT: TTokens;
  Used: TBoolArray;
  Grams: TStringList;
  Pairs: TPairArray;
  First: array of Integer;
  I, J, K, R0, R1, S, Hits, BMin, BMax, TMin, TMax, NP, TokB0, TokB1, W, TW, Left, Right: Integer;
  Key: string;
  Acc, Span, Total: Double;
  StretchOf: array of Integer;
  BestStretch, BestHits, St, NWork: Integer;
  HitsOf: array of Integer;
  Work: array of Integer;   // pairs: first, last book token
begin
  // book tokens of every word, and the first token of each word
  BT.Norm := nil;
  BT.Word := nil;
  BT.Count := 0;
  BT.SilenceAfter := nil;
  for I := 0 to High(ABookWords) do
    AddTokens(ABookWords[I], I, BT, PrevOf(ABookWords, I));
  First := nil;
  SetLength(First, Length(ABookWords) + 1);
  for I := 0 to High(First) do
    First[I] := BT.Count;
  for I := BT.Count - 1 downto 0 do
    First[BT.Word[I]] := I;
  for I := High(ABookWords) - 1 downto 0 do
    if First[I] > First[I + 1] then
      First[I] := First[I + 1];
  // transcript words used by the alignment
  Used := nil;
  SetLength(Used, Length(AWords));
  for I := 0 to High(AResult) do
    if AResult[I].WordIndex >= 0 then
      for J := AResult[I].WordIndex to High(AWords) do
      begin
        if (J > AResult[I].WordIndex) and (AWords[J].T0 >= AResult[I].T1) then
          Break;
        Used[J] := True;
      end;
  // unpaired stretches of transcript tokens: number each, index their grams
  StretchOf := nil;
  SetLength(StretchOf, ATrans.Count);
  S := 0;
  I := 0;
  while I < ATrans.Count do
  begin
    StretchOf[I] := -1;
    if Used[ATrans.Word[I]] then
    begin
      Inc(I);
      Continue;
    end;
    J := I;
    while (J < ATrans.Count) and not Used[ATrans.Word[J]] do
      Inc(J);
    if ATrans.Word[J - 1] - ATrans.Word[I] + 1 >= RELOCATE_MIN_STRETCH then
    begin
      for K := I to J - 1 do
        StretchOf[K] := S;
      Inc(S);
    end
    else
      for K := I to J - 1 do
        StretchOf[K] := -1;
    I := J;
  end;
  if S = 0 then
    Exit;
  Grams := TStringList.Create;
  try
    Grams.Sorted := True;
    Grams.Duplicates := dupAccept;
    for I := 0 to ATrans.Count - ANCHOR_N do
      if (StretchOf[I] >= 0) and (StretchOf[I + ANCHOR_N - 1] = StretchOf[I]) then
        Grams.AddObject(string(ATrans.Norm[I] + ' ' + ATrans.Norm[I + 1] + ' ' + ATrans.Norm[I + 2]),
          TObject(NativeInt(I)));
    HitsOf := nil;
    SetLength(HitsOf, S);
    // runs of book words not spoken
    I := 0;
    while I <= High(AResult) do
    begin
      if AResult[I].Match <> wamNotSpoken then
      begin
        Inc(I);
        Continue;
      end;
      R0 := I;
      while (I <= High(AResult)) and (AResult[I].Match in [wamNotSpoken, wamNone]) do
        Inc(I);
      R1 := I - 1;
      if R1 - R0 + 1 < RELOCATE_MIN_WORDS then
        Continue;
      // token ranges still to place: the run, then what is left of it on
      // either side of each part found (a run can hold several notes)
      NWork := 1;
      SetLength(Work, 2);
      Work[0] := First[R0];
      Work[1] := First[R1 + 1] - 1;
      while NWork > 0 do
      begin
      Dec(NWork);
      TokB0 := Work[2 * NWork];
      TokB1 := Work[2 * NWork + 1];
      if TokB1 - TokB0 + 1 < RELOCATE_MIN_WORDS then
        Continue;
      // the stretch with the most hits
      for K := 0 to S - 1 do
        HitsOf[K] := 0;
      for J := TokB0 to TokB1 - ANCHOR_N + 1 do
      begin
        Key := string(BT.Norm[J] + ' ' + BT.Norm[J + 1] + ' ' + BT.Norm[J + 2]);
        K := Grams.IndexOf(Key);
        if K < 0 then
          Continue;
        while (K > 0) and (Grams[K - 1] = Key) do
          Dec(K);
        while (K < Grams.Count) and (Grams[K] = Key) do
        begin
          St := StretchOf[Integer(NativeInt(Grams.Objects[K]))];
          if St >= 0 then
            Inc(HitsOf[St]);
          Inc(K);
        end;
      end;
      BestStretch := -1;
      BestHits := 0;
      for K := 0 to S - 1 do
        if HitsOf[K] > BestHits then
        begin
          BestHits := HitsOf[K];
          BestStretch := K;
        end;
      if BestHits < RELOCATE_MIN_HITS then
        Continue;
      // the hits in that stretch bound the parts to align
      BMin := MaxInt;
      BMax := -1;
      TMin := MaxInt;
      TMax := -1;
      Hits := 0;
      for J := TokB0 to TokB1 - ANCHOR_N + 1 do
      begin
        Key := string(BT.Norm[J] + ' ' + BT.Norm[J + 1] + ' ' + BT.Norm[J + 2]);
        K := Grams.IndexOf(Key);
        if K < 0 then
          Continue;
        while (K > 0) and (Grams[K - 1] = Key) do
          Dec(K);
        while (K < Grams.Count) and (Grams[K] = Key) do
        begin
          TW := Integer(NativeInt(Grams.Objects[K]));
          if StretchOf[TW] = BestStretch then
          begin
            Inc(Hits);
            if J < BMin then
              BMin := J;
            if J > BMax then
              BMax := J;
            if TW < TMin then
              TMin := TW;
            if TW > TMax then
              TMax := TW;
            Break;
          end;
          Inc(K);
        end;
      end;
      if (Hits < RELOCATE_MIN_HITS) or (Hits < RELOCATE_MIN_DENSITY * (BMax - BMin + 1)) then
        Continue;
      Pairs := nil;
      NP := 0;
      AlignGap(BT, ATrans, BMin, BMax + ANCHOR_N - 1, TMin, TMax + ANCHOR_N - 1, False, Pairs, NP);
      // the book words paired take the times where they were spoken
      for J := 0 to NP - 1 do
      begin
        W := BT.Word[Pairs[J].B];
        TW := ATrans.Word[Pairs[J].T];
        if AResult[W].Match <> wamMoved then
        begin
          AResult[W].Match := wamMoved;
          AResult[W].WordIndex := TW;
          AResult[W].T0 := AWords[TW].T0;
          AResult[W].T1 := AWords[TW].T1;
        end
        else
        begin
          if AWords[TW].T0 < AResult[W].T0 then
            AResult[W].T0 := AWords[TW].T0;
          if AWords[TW].T1 > AResult[W].T1 then
            AResult[W].T1 := AWords[TW].T1;
        end;
        Used[TW] := True;
      end;
      for J := TMin to TMax + ANCHOR_N - 1 do
        if (J < ATrans.Count) and (StretchOf[J] = BestStretch) then
          StretchOf[J] := -1;   // that part of the stretch is taken
      // the rest of the run on either side, to be placed in turn
      if Length(Work) < 2 * (NWork + 2) then
        SetLength(Work, 2 * (NWork + 2));
      Work[2 * NWork] := TokB0;
      Work[2 * NWork + 1] := BMin - 1;
      Inc(NWork);
      Work[2 * NWork] := BMax + ANCHOR_N;
      Work[2 * NWork + 1] := TokB1;
      Inc(NWork);
      // words of the run between moved ones: placed between them
      W := BT.Word[BMin];
      J := BT.Word[BMax + ANCHOR_N - 1];
      Left := -1;
      for K := W to J do
        if AResult[K].Match = wamMoved then
        begin
          if (Left >= 0) and (K - Left > 1) then
          begin
            Total := 0;
            for Right := Left + 1 to K - 1 do
              Total := Total + WordWeight(ABookWords[Right]);
            Acc := AResult[Left].T1;
            Span := AResult[K].T0 - AResult[Left].T1;
            if Span < 0 then
              Span := 0;
            for Right := Left + 1 to K - 1 do
              if AResult[Right].Match = wamNotSpoken then
              begin
                AResult[Right].T0 := Round(Acc);
                Acc := Acc + Span * WordWeight(ABookWords[Right]) / Total;
                AResult[Right].T1 := Round(Acc);
                AResult[Right].Match := wamMoved;
              end
              else
                Acc := Acc + Span * WordWeight(ABookWords[Right]) / Total;
          end;
          Left := K;
        end;
      end;
    end;
  finally
    Grams.Free;
  end;
end;

function WhisperAlignText(const ABookWords: TWhisperStringArray; const AWords: TWhisperWordArray;
  out AStats: TWhisperAlignStats): TWhisperAlignedWordArray;
var
  Trans: TTokens;
  Excluded: TBoolArray;
  I, W, Removed, Run, RunStart: Integer;
  Counts, Map, MapBook: TStringList;
  Learned: Boolean;
begin
  AStats := Default(TWhisperAlignStats);
  AStats.BookWords := Length(ABookWords);
  AStats.TranscriptWords := Length(AWords);
  AStats.LongestRunStart := -1;
  Result := nil;
  SetLength(Result, Length(ABookWords));
  Excluded := nil;
  SetLength(Excluded, Length(ABookWords));
  Trans.Norm := nil;
  Trans.Word := nil;
  Trans.Count := 0;
  Trans.SilenceAfter := nil;
  for I := 0 to High(AWords) do
    if I > 0 then
      AddTokens(AWords[I].Text, I, Trans, AWords[I - 1].Text)
    else
      AddTokens(AWords[I].Text, I, Trans);
  SetLength(Trans.SilenceAfter, Trans.Count);
  for I := 0 to Trans.Count - 1 do
  begin
    W := Trans.Word[I];
    Trans.SilenceAfter[I] := (W < High(AWords)) and ((I = Trans.Count - 1) or (Trans.Word[I + 1] <> W)) and
      (AWords[W + 1].T0 - AWords[W].T1 >= WHISPER_ALIGN_SILENCE);
  end;
  Counts := TStringList.Create;
  Map := TStringList.Create;
  MapBook := TStringList.Create;
  try
    Counts.Sorted := True;
    Map.Sorted := True;
    repeat
      Inc(AStats.Passes);
      Removed := AlignPass(ABookWords, AWords, Trans, Excluded, Result, AStats, Counts);
      Inc(AStats.Isolated, Removed);
    until (Removed = 0) or (AStats.Passes >= MAX_PASSES);
    // the recogniser's habits: learn them, then align again with them
    LearnHabits(ABookWords, Counts, Map, MapBook, AStats);
    Learned := Map.Count > 0;
    if Learned then
    begin
      for I := 0 to Trans.Count - 1 do
      begin
        W := Map.IndexOf(string(Trans.Norm[I]));
        if W >= 0 then
          Trans.Norm[I] := UTF8String(MapBook[Integer(NativeInt(Map.Objects[W]))]);
      end;
      // the clusters already taken out stay out
      repeat
        Inc(AStats.Passes);
        Removed := AlignPass(ABookWords, AWords, Trans, Excluded, Result, AStats, Counts);
        Inc(AStats.Isolated, Removed);
      until (Removed = 0) or (AStats.Passes >= 2 * MAX_PASSES);
      // book words paired through a habit
      for I := 0 to High(Result) do
        if (Result[I].Match = wamExact) and (Result[I].WordIndex >= 0) and
          (Map.IndexOf(WhisperNormalizeWord(AWords[Result[I].WordIndex].Text)) >= 0) then
          Inc(AStats.LearnedWords);
    end;
  finally
    MapBook.Free;
    Map.Free;
    Counts.Free;
  end;
  Relocate(ABookWords, AWords, Trans, Result);

  Run := 0;
  RunStart := 0;
  for I := 0 to High(Result) do
  begin
    case Result[I].Match of
      wamExact: Inc(AStats.Exact);
      wamSimilar: Inc(AStats.Similar);
      wamInterpolated: Inc(AStats.Interpolated);
      wamNotSpoken: Inc(AStats.NotSpoken);
      wamNotHeard: Inc(AStats.NotHeard);
      wamMoved: Inc(AStats.Moved);
    else
      Inc(AStats.Punctuation);
    end;
    if Result[I].Match = wamInterpolated then
    begin
      if Run = 0 then
        RunStart := I;
      Inc(Run);
      if Run > AStats.LongestRun then
      begin
        AStats.LongestRun := Run;
        AStats.LongestRunStart := RunStart;
      end;
    end
    else if Result[I].Match <> wamNone then
      Run := 0;
  end;
end;

function WhisperSplitBookWords(const AWords: TWhisperStringArray; out AMap: TWhisperIndexArray): TWhisperStringArray;
var
  I, K, N: Integer;
  Parts: TWhisperStringArray;
begin
  Result := nil;
  AMap := nil;
  SetLength(Result, Length(AWords));
  SetLength(AMap, Length(AWords));
  N := 0;
  for I := 0 to High(AWords) do
  begin
    Parts := WhisperSplitText(AWords[I]);
    if Length(Parts) = 0 then
    begin
      // white space or dashes only: kept as one (it gets no time)
      SetLength(Parts, 1);
      Parts[0] := AWords[I];
    end;
    if N + Length(Parts) > Length(Result) then
    begin
      SetLength(Result, (N + Length(Parts)) * 2);
      SetLength(AMap, Length(Result));
    end;
    for K := 0 to High(Parts) do
    begin
      Result[N] := Parts[K];
      AMap[N] := I;
      Inc(N);
    end;
  end;
  SetLength(Result, N);
  SetLength(AMap, N);
end;

function WhisperJoinAligned(const AAligned: TWhisperAlignedWordArray; const AMap: TWhisperIndexArray;
  ACount: Integer): TWhisperAlignedWordArray;
var
  I, W: Integer;
  Seen: array of Boolean;
begin
  Result := nil;
  SetLength(Result, ACount);
  Seen := nil;
  SetLength(Seen, ACount);
  for I := 0 to ACount - 1 do
  begin
    Result[I].T0 := -1;
    Result[I].T1 := -1;
    Result[I].Match := wamNone;
    Result[I].WordIndex := -1;
  end;
  for I := 0 to High(AAligned) do
  begin
    W := AMap[I];
    if (W < 0) or (W >= ACount) then
      Continue;
    if AAligned[I].T0 < 0 then
    begin
      // no time: the word's kind until a timed part comes
      if not Seen[W] and (Result[W].Match = wamNone) then
        Result[W].Match := AAligned[I].Match;
      Continue;
    end;
    if not Seen[W] then
    begin
      Seen[W] := True;
      Result[W] := AAligned[I];
    end
    else if AAligned[I].T1 > Result[W].T1 then
      Result[W].T1 := AAligned[I].T1;
  end;
end;

function WhisperAlignRegions(const AAligned: TWhisperAlignedWordArray; AMinWords: Integer): TWhisperAlignRegionArray;
var
  I, J, N, K: Integer;
  M: TWhisperAlignMatch;
begin
  Result := nil;
  N := 0;
  I := 0;
  while I <= High(AAligned) do
  begin
    M := AAligned[I].Match;
    if not (M in [wamInterpolated, wamNotSpoken, wamNotHeard, wamMoved]) then
    begin
      Inc(I);
      Continue;
    end;
    J := I;
    while (J < High(AAligned)) and ((AAligned[J + 1].Match = M) or (AAligned[J + 1].Match = wamNone)) do
      Inc(J);
    while (J > I) and (AAligned[J].Match = wamNone) do
      Dec(J);
    if J - I + 1 >= AMinWords then
    begin
      SetLength(Result, N + 1);
      Result[N].First := I;
      Result[N].Last := J;
      Result[N].Match := M;
      if M <> wamNotSpoken then
        Result[N].Time := AAligned[I].T0
      else
      begin
        Result[N].Time := -1;
        K := I - 1;
        while (K >= 0) and (AAligned[K].T1 < 0) do
          Dec(K);
        if K >= 0 then
          Result[N].Time := AAligned[K].T1;
      end;
      Inc(N);
    end;
    I := J + 1;
  end;
end;

function WhisperLineMatchName(AMatch: TWhisperLineMatch): string;
begin
  Result := LINE_MATCH_NAMES[AMatch];
end;

function WhisperCheckLine(const AExpected, AHeard: string): TWhisperLineCheck;
var
  Heard: TWhisperStringArray;
  BT, HT: TTokens;
  Pairs: TPairArray;
  N, I, W, Hearable: Integer;
  Tokens, PairedTokens, ExactTokens: TIntArray;
  HeardUsed: TBoolArray;
begin
  Result := Default(TWhisperLineCheck);
  Result.Words := WhisperSplitText(AExpected);
  Heard := WhisperSplitText(AHeard);
  SetLength(Result.Matches, Length(Result.Words));
  // tokens of both sides, as AlignPass makes them
  BT.Norm := nil;
  BT.Word := nil;
  BT.Count := 0;
  BT.SilenceAfter := nil;
  for I := 0 to High(Result.Words) do
    AddTokens(Result.Words[I], I, BT, PrevOf(Result.Words, I));
  HT.Norm := nil;
  HT.Word := nil;
  HT.Count := 0;
  HT.SilenceAfter := nil;
  for I := 0 to High(Heard) do
    AddTokens(Heard[I], I, HT, PrevOf(Heard, I));
  // one gap: the whole line against all that was heard (a line is small)
  Pairs := nil;
  N := 0;
  AlignGap(BT, HT, 0, BT.Count - 1, 0, HT.Count - 1, False, Pairs, N);
  // per word of the line: its tokens, those paired, those paired exactly
  Tokens := nil;
  PairedTokens := nil;
  ExactTokens := nil;
  SetLength(Tokens, Length(Result.Words));
  SetLength(PairedTokens, Length(Result.Words));
  SetLength(ExactTokens, Length(Result.Words));
  for I := 0 to BT.Count - 1 do
    Inc(Tokens[BT.Word[I]]);
  HeardUsed := nil;
  SetLength(HeardUsed, Length(Heard));
  for I := 0 to N - 1 do
  begin
    W := BT.Word[Pairs[I].B];
    Inc(PairedTokens[W]);
    if Pairs[I].Exact then
      Inc(ExactTokens[W]);
    HeardUsed[HT.Word[Pairs[I].T]] := True;
  end;
  // a token paired twice (a two-for-one join) counts once
  Hearable := 0;
  for W := 0 to High(Result.Words) do
  begin
    if Tokens[W] = 0 then
      Result.Matches[W] := wlmNone
    else if (ExactTokens[W] >= Tokens[W]) and (PairedTokens[W] >= Tokens[W]) then
      Result.Matches[W] := wlmExact
    else if PairedTokens[W] > 0 then
      Result.Matches[W] := wlmSimilar
    else
      Result.Matches[W] := wlmMissing;
    case Result.Matches[W] of
      wlmExact: Inc(Result.Exact);
      wlmSimilar: Inc(Result.Similar);
      wlmMissing: Inc(Result.Missing);
    end;
    if Tokens[W] > 0 then
      Inc(Hearable);
  end;
  // words heard that nothing in the line paired with (a word of only
  // punctuation is neither heard nor extra)
  for I := 0 to High(Heard) do
    if not HeardUsed[I] and (WhisperNormalizeWord(Heard[I]) <> '') then
    begin
      SetLength(Result.Extra, Length(Result.Extra) + 1);
      Result.Extra[High(Result.Extra)] := Heard[I];
    end;
  if Hearable > 0 then
  begin
    Result.Score := (Result.Exact + Result.Similar / 2 - LINE_EXTRA_PENALTY * Length(Result.Extra)) / Hearable;
    if Result.Score < 0 then
      Result.Score := 0;
  end;
end;

{ TWhisperScript }

const
  { Longest speaker's name, characters. }
  SCRIPT_MAX_NAME = 40;

{ True when ALine (trimmed) starts with a speaker's name: capitals (and
  spaces, apostrophes, hyphens, full stops; two letters at least) ending
  with '.' or ':' and then the end of the line (AName alone) or a space and
  the speech (ASpeech). The name runs to the LAST such stop before the
  first character a name cannot hold ("MRS. HALE: I'm going", "MR.
  HENDERSON. Well"); a ':' always ends it. }
function ScriptName(const ALine: string; out AName, ASpeech: string): Boolean;
var
  I, Letters, Stop: Integer;
  C: Char;
begin
  AName := '';
  ASpeech := '';
  Letters := 0;
  Stop := 0;
  for I := 1 to Length(ALine) do
  begin
    C := ALine[I];
    if CharInSet(C, ['A'..'Z']) then
      Inc(Letters)
    else if CharInSet(C, ['.', ':']) and (Letters >= 2) and (ALine[I - 1] <> ' ') and
      ((I = Length(ALine)) or (ALine[I + 1] = ' ')) then
    begin
      if I - 1 > SCRIPT_MAX_NAME then
        Break;
      Stop := I;
      if C = ':' then
        Break;
    end
    else if not CharInSet(C, [' ', '''', '-', '.']) then
      Break;
  end;
  Result := Stop > 0;
  if Result then
  begin
    AName := Trim(Copy(ALine, 1, Stop - 1));
    ASpeech := Trim(Copy(ALine, Stop + 1, MaxInt));
  end;
end;

{ True when ALine is a play's ACT or SCENE heading: the word in capitals,
  a space, a number (Roman or not) and a full stop ("ACT I.", "SCENE II.
  The sea-coast."). A contents list ("ACT I", "Scene I. ...") and "SCENE:
  A City in Illyria" are not. }
function ScriptHeading(const ALine: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  if Pos('ACT ', ALine) = 1 then
    I := 5
  else if Pos('SCENE ', ALine) = 1 then
    I := 7
  else
    Exit;
  if (I > Length(ALine)) or not CharInSet(ALine[I], ['I', 'V', 'X', 'L', 'C', '0'..'9']) then
    Exit;
  while (I <= Length(ALine)) and CharInSet(ALine[I], ['I', 'V', 'X', 'L', 'C', '0'..'9']) do
    Inc(I);
  Result := (I <= Length(ALine)) and (ALine[I] = '.');
end;

{ AText without what is in [ ] and without Gutenberg's italic marks ('_'),
  runs of white space as one space. }
function ScriptSpoken(const AText: string): string;
var
  I, Depth: Integer;
  C: Char;
begin
  Result := '';
  Depth := 0;
  for I := 1 to Length(AText) do
  begin
    C := AText[I];
    if C = '[' then
      Inc(Depth)
    else if C = ']' then
    begin
      if Depth > 0 then
        Dec(Depth);
    end
    else if (Depth = 0) and (C <> '_') then
    begin
      if CharInSet(C, [#9, #10, #13]) then
        C := ' ';
      if (C <> ' ') or ((Result <> '') and (Result[Length(Result)] <> ' ')) then
        Result := Result + C;
    end;
  end;
  Result := Trim(Result);
end;

procedure TWhisperScript.LoadFromText(const AText: string);
var
  Src: TStringList;
  I, First, Last: Integer;
  Line, Name, Speech, Section, Speaker, Text: string;
  HasNames, InSpeech: Boolean;

  { Ends the speech being collected. }
  procedure Flush;
  var
    L: TWhisperScriptLine;
  begin
    Text := ScriptSpoken(Text);
    if Text <> '' then
    begin
      L.Speaker := Speaker;
      L.Text := Text;
      L.Words := WhisperSplitText(Text);
      L.FirstWord := FWordCount;
      L.Section := Section;
      Inc(FWordCount, Length(L.Words));
      SetLength(FLines, Length(FLines) + 1);
      FLines[High(FLines)] := L;
    end;
    Text := '';
  end;

begin
  FLines := nil;
  FWordCount := 0;
  Src := TStringList.Create;
  try
    Src.Text := AText;
    // a Gutenberg file: only what is between its START and END lines
    First := 0;
    Last := Src.Count - 1;
    for I := 0 to Src.Count - 1 do
      if Pos('*** START OF', Src[I]) = 1 then
        First := I + 1
      else if (Pos('*** END OF', Src[I]) = 1) and (I > First) then
      begin
        Last := I - 1;
        Break;
      end;
    // a play with ACT / SCENE headings starts at the first (what is before
    // it - a contents list, the characters - is not spoken)
    for I := First to Last do
      if ScriptHeading(Src[I]) then
      begin
        First := I;
        Break;
      end;
    // speakers' names at all?
    HasNames := False;
    for I := First to Last do
      if (Src[I] <> '') and not CharInSet(Src[I][1], [' ', #9]) and ScriptName(Trim(Src[I]), Name, Speech) and
        not ScriptHeading(Src[I]) then
      begin
        HasNames := True;
        Break;
      end;
    Section := '';
    Speaker := '';
    Text := '';
    InSpeech := not HasNames;
    for I := First to Last do
    begin
      Line := TrimRight(Src[I]);
      if Trim(Line) = '' then
      begin
        // a blank line ends a speech (and a paragraph)
        Flush;
        if HasNames then
          InSpeech := False;
        Continue;
      end;
      // indented: a stage direction (" Enter Viola.") - but inside a
      // speech, a song or verse set in ("  O mistress mine")
      if CharInSet(Line[1], [' ', #9]) and not (HasNames and InSpeech) then
        Continue;
      if ScriptHeading(Line) then
      begin
        Flush;
        if Pos('ACT ', Line) = 1 then
          Section := Trim(Line)
        else if Pos(' SCENE', Section) > 0 then
          Section := Copy(Section, 1, Pos(' SCENE', Section) - 1) + ' ' + Trim(Line)
        else
          Section := Trim(Section + ' ' + Trim(Line));
        if HasNames then
          InSpeech := False;
        Continue;
      end;
      // a name is never set in (" M.O.A.I. doth sway" is a song's line)
      if HasNames and not CharInSet(Line[1], [' ', #9]) and ScriptName(Trim(Line), Name, Speech) then
      begin
        Flush;
        Speaker := Name;
        Text := Speech;
        InSpeech := True;
        Continue;
      end;
      if not InSpeech then
        Continue;   // text outside a speech: the list of characters, a title
      if Text <> '' then
        Text := Text + ' ';
      Text := Text + Line;
    end;
    Flush;
  finally
    Src.Free;
  end;
end;

function TWhisperScript.Speakers: TWhisperStringArray;
var
  I, J: Integer;
  Seen: Boolean;
begin
  Result := nil;
  for I := 0 to High(FLines) do
  begin
    if FLines[I].Speaker = '' then
      Continue;
    Seen := False;
    for J := 0 to High(Result) do
      if Result[J] = FLines[I].Speaker then
      begin
        Seen := True;
        Break;
      end;
    if not Seen then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := FLines[I].Speaker;
    end;
  end;
end;

function TWhisperScript.LineOfWord(AWord: Integer): Integer;
var
  Lo, Hi, Mid: Integer;
begin
  Result := -1;
  if (AWord < 0) or (AWord >= FWordCount) then
    Exit;
  Lo := 0;
  Hi := High(FLines);
  while Lo <= Hi do
  begin
    Mid := (Lo + Hi) div 2;
    if FLines[Mid].FirstWord > AWord then
      Hi := Mid - 1
    else if FLines[Mid].FirstWord + Length(FLines[Mid].Words) <= AWord then
      Lo := Mid + 1
    else
      Exit(Mid);
  end;
end;

function TWhisperScript.IsPart(ALine: Integer; const APart: string): Boolean;
var
  S, P: string;
begin
  Result := False;
  if (ALine < 0) or (ALine > High(FLines)) or (Trim(APart) = '') then
    Exit;
  S := UpperCase(FLines[ALine].Speaker);
  P := UpperCase(Trim(APart));
  Result := (S = P) or (Pos(P + ' ', S) = 1);
end;

{ TWhisperScriptFollower }

const
  { Script tokens before the reading searched (a phrase said again). }
  FOLLOW_BACK = 40;
  { Script tokens after the reading searched, at least (several speeches). }
  FOLLOW_AHEAD = 300;
  { Trace of the fitting alignment: a heard token paired with a script one. }
  TRACE_PAIR = 0;
  { ... a heard token added (not in the script there). }
  TRACE_EXTRA = 1;
  { ... a script token passed over. }
  TRACE_SKIP = 2;
  { Word marks: not heard yet. }
  MARK_NONE = 0;
  { ... heard as written. }
  MARK_EXACT = 1;
  { ... heard a little differently. }
  MARK_SIMILAR = 2;
  { ... passed over. }
  MARK_MISSING = 3;

type
  { What a follower keeps of its script. }
  TFollowData = class
  public
    { The script's tokens (Word = script word index). }
    Tokens: TTokens;
    { First token of each script word (Tokens.Count for a word without
      tokens at the end); one more entry: Tokens.Count. }
    WordToken: TIntArray;
    { A mark per script word (MARK_...). }
    Marks: array of Byte;
    { Extra words heard in each line. }
    LineExtra: array of TWhisperStringArray;
  end;

constructor TWhisperScriptFollower.Create(AScript: TWhisperScript);
var
  D: TFollowData;
  L, W, G: Integer;
begin
  inherited Create;
  FScript := AScript;
  D := TFollowData.Create;
  FData := D;
  D.Tokens.Norm := nil;
  D.Tokens.Word := nil;
  D.Tokens.Count := 0;
  D.Tokens.SilenceAfter := nil;
  SetLength(D.WordToken, FScript.WordCount + 1);
  SetLength(D.Marks, FScript.WordCount);
  SetLength(D.LineExtra, Length(FScript.Lines));
  G := 0;
  for L := 0 to High(FScript.Lines) do
    for W := 0 to High(FScript.Lines[L].Words) do
    begin
      D.WordToken[G] := D.Tokens.Count;
      AddTokens(FScript.Lines[L].Words[W], G, D.Tokens, PrevOf(FScript.Lines[L].Words, W));
      Inc(G);
    end;
  D.WordToken[FScript.WordCount] := D.Tokens.Count;
  FPos := 0;
end;

destructor TWhisperScriptFollower.Destroy;
begin
  FData.Free;
  inherited;
end;

function TWhisperScriptFollower.TokenOfWord(AWord: Integer): Integer;
var
  D: TFollowData;
begin
  D := TFollowData(FData);
  if AWord < 0 then
    AWord := 0;
  if AWord > FScript.WordCount then
    AWord := FScript.WordCount;
  Result := D.WordToken[AWord];
end;

function TWhisperScriptFollower.Fit(const AHeard: TWhisperStringArray; AB0, AB1: Integer;
  var AResult: TWhisperFollow): Boolean;
var
  D: TFollowData;
  HT: TTokens;
  M, N, I, J, Best, T, FirstT, LastT, W, W0, W1, Stride: Integer;
  Prev, Cur, Swap: array of Double;
  Trace: array of Byte;
  Diag, Up, Left, Cost, BestCost: Double;
  Pair: TIntArray;      // script token paired with each heard token (-1 none)
  PairExact: TBoolArray;
  ExactPairs, SimilarPairs: Integer;
  TokExact, TokPaired, TokCount: TIntArray;
  HeardUsed: TBoolArray;
begin
  Result := False;
  D := TFollowData(FData);
  HT.Norm := nil;
  HT.Word := nil;
  HT.Count := 0;
  HT.SilenceAfter := nil;
  for I := 0 to High(AHeard) do
    AddTokens(AHeard[I], I, HT, PrevOf(AHeard, I));
  M := HT.Count;
  N := AB1 - AB0 + 1;
  if (M = 0) or (N <= 0) or (Int64(M) * N > MAX_GAP_CELLS) then
    Exit;
  // the fitting alignment: all heard tokens, a stretch of the script
  // (free to start and end anywhere), rows = heard, columns = script
  Stride := N + 1;
  Prev := nil;
  Cur := nil;
  Trace := nil;
  SetLength(Prev, N + 1);
  SetLength(Cur, N + 1);
  SetLength(Trace, (M + 1) * Stride);
  for J := 0 to N do
    Prev[J] := 0;
  for I := 1 to M do
  begin
    Cur[0] := I * COST_GAP;
    Trace[I * Stride] := TRACE_EXTRA;
    for J := 1 to N do
    begin
      if HT.Norm[I - 1] = D.Tokens.Norm[AB0 + J - 1] then
        Diag := Prev[J - 1]
      else if Similar(HT.Norm[I - 1], D.Tokens.Norm[AB0 + J - 1]) then
        Diag := Prev[J - 1] + COST_SIMILAR
      else
        Diag := Prev[J - 1] + COST_GAP;   // a word heard wrong: as one gap, not two
      Up := Prev[J] + COST_GAP;
      Left := Cur[J - 1] + COST_GAP;
      if (Diag <= Up) and (Diag <= Left) then
      begin
        Cur[J] := Diag;
        Trace[I * Stride + J] := TRACE_PAIR;
      end
      else if Up <= Left then
      begin
        Cur[J] := Up;
        Trace[I * Stride + J] := TRACE_EXTRA;
      end
      else
      begin
        Cur[J] := Left;
        Trace[I * Stride + J] := TRACE_SKIP;
      end;
    end;
    Swap := Prev;
    Prev := Cur;
    Cur := Swap;
  end;
  // the end: least cost; of equal ones the nearest the reading
  Best := 0;
  BestCost := MaxInt;
  for J := 0 to N do
  begin
    Cost := Prev[J] + 0.0001 * Abs(AB0 + J - 1 - (FPos + M - 1));
    if Cost < BestCost then
    begin
      BestCost := Cost;
      Best := J;
    end;
  end;
  // back: which heard token went with which script token
  Pair := nil;
  PairExact := nil;
  SetLength(Pair, M);
  SetLength(PairExact, M);
  for I := 0 to M - 1 do
    Pair[I] := -1;
  I := M;
  J := Best;
  while I > 0 do
  begin
    case Trace[I * Stride + J] of
      TRACE_PAIR:
        begin
          if (HT.Norm[I - 1] = D.Tokens.Norm[AB0 + J - 1]) or Similar(HT.Norm[I - 1], D.Tokens.Norm[AB0 + J - 1]) then
          begin
            Pair[I - 1] := AB0 + J - 1;
            PairExact[I - 1] := HT.Norm[I - 1] = D.Tokens.Norm[AB0 + J - 1];
          end;
          Dec(I);
          Dec(J);
        end;
      TRACE_EXTRA:
        Dec(I);
    else
      Dec(J);
    end;
  end;
  ExactPairs := 0;
  SimilarPairs := 0;
  FirstT := -1;
  LastT := -1;
  for I := 0 to M - 1 do
    if Pair[I] >= 0 then
    begin
      if PairExact[I] then
        Inc(ExactPairs)
      else
        Inc(SimilarPairs);
      if FirstT < 0 then
        FirstT := Pair[I];
      LastT := Pair[I];
    end;
  // good enough: half of what was heard, two exactly when 3+ were heard
  if (FirstT < 0) or (ExactPairs + SimilarPairs / 2 < M / 2) or ((M >= 3) and (ExactPairs < 2)) or
    ((M < 3) and (ExactPairs < 1)) then
    Exit;
  Result := True;
  // per script word of the match: its tokens, those paired, exactly
  W0 := D.Tokens.Word[FirstT];
  W1 := D.Tokens.Word[LastT];
  TokCount := nil;
  TokPaired := nil;
  TokExact := nil;
  SetLength(TokCount, W1 - W0 + 1);
  SetLength(TokPaired, W1 - W0 + 1);
  SetLength(TokExact, W1 - W0 + 1);
  for T := TokenOfWord(W0) to TokenOfWord(W1 + 1) - 1 do
    Inc(TokCount[D.Tokens.Word[T] - W0]);
  HeardUsed := nil;
  SetLength(HeardUsed, Length(AHeard));
  for I := 0 to M - 1 do
    if Pair[I] >= 0 then
    begin
      W := D.Tokens.Word[Pair[I]] - W0;
      Inc(TokPaired[W]);
      if PairExact[I] then
        Inc(TokExact[W]);
      HeardUsed[HT.Word[I]] := True;
    end;
  AResult.Found := True;
  AResult.FirstWord := W0;
  AResult.LastWord := W1;
  AResult.FirstLine := FScript.LineOfWord(W0);
  AResult.LastLine := FScript.LineOfWord(W1);
  AResult.Exact := 0;
  AResult.Similar := 0;
  AResult.Missing := 0;
  for W := 0 to W1 - W0 do
  begin
    if TokCount[W] = 0 then
      Continue;   // punctuation only
    if (TokExact[W] >= TokCount[W]) and (TokPaired[W] >= TokCount[W]) then
    begin
      D.Marks[W0 + W] := MARK_EXACT;
      Inc(AResult.Exact);
    end
    else if TokPaired[W] > 0 then
    begin
      D.Marks[W0 + W] := MARK_SIMILAR;
      Inc(AResult.Similar);
    end
    else
    begin
      D.Marks[W0 + W] := MARK_MISSING;
      Inc(AResult.Missing);
    end;
  end;
  AResult.Extra := nil;
  for I := 0 to High(AHeard) do
    if not HeardUsed[I] and (WhisperNormalizeWord(AHeard[I]) <> '') then
    begin
      SetLength(AResult.Extra, Length(AResult.Extra) + 1);
      AResult.Extra[High(AResult.Extra)] := AHeard[I];
    end;
end;

function TWhisperScriptFollower.Hear(const AText: string): TWhisperFollow;
var
  D: TFollowData;
  Heard: TWhisperStringArray;
  OldPos, B0, B1, OldWord, L, W, LineEnd, I, Ahead: Integer;
begin
  D := TFollowData(FData);
  Result := Default(TWhisperFollow);
  Result.FirstLine := -1;
  Result.LastLine := -1;
  Result.FirstWord := -1;
  Result.LastWord := -1;
  Result.SkippedFirstLine := -1;
  Result.SkippedLastLine := -1;
  Heard := WhisperSplitText(AText);
  if (Length(Heard) = 0) or (D.Tokens.Count = 0) then
    Exit;
  OldPos := FPos;
  Ahead := FOLLOW_AHEAD;
  if 4 * Length(Heard) > Ahead then
    Ahead := 4 * Length(Heard);
  B0 := FPos - FOLLOW_BACK;
  if B0 < 0 then
    B0 := 0;
  B1 := FPos + Ahead;
  if B1 > D.Tokens.Count - 1 then
    B1 := D.Tokens.Count - 1;
  if not Fit(Heard, B0, B1, Result) then
  begin
    // not near the reading: anywhere in the script - for three words or
    // more (one word is in a play a hundred times)
    if (Length(Heard) < 3) or ((B0 = 0) and (B1 = D.Tokens.Count - 1)) or
      not Fit(Heard, 0, D.Tokens.Count - 1, Result) then
      Exit;
    Result.Jumped := True;
  end;
  // lines passed over between the reading and the match (not after a
  // jump: the reader chose to go there)
  OldWord := FScript.WordCount;
  if OldPos < D.Tokens.Count then
    OldWord := D.Tokens.Word[OldPos];
  if (Result.FirstWord > OldWord) and not Result.Jumped then
  begin
    for W := OldWord to Result.FirstWord - 1 do
      if D.Marks[W] = MARK_NONE then
        D.Marks[W] := MARK_MISSING;
    for L := FScript.LineOfWord(OldWord) to Result.FirstLine - 1 do
      if (L >= 0) and (FScript.Lines[L].FirstWord >= OldWord) and (Length(FScript.Lines[L].Words) > 0) then
      begin
        if Result.SkippedFirstLine < 0 then
          Result.SkippedFirstLine := L;
        Result.SkippedLastLine := L;
      end;
  end;
  // the reading goes on after the match; a line ended but for its last
  // word is done (the word missed)
  L := Result.LastLine;
  LineEnd := FScript.Lines[L].FirstWord + Length(FScript.Lines[L].Words) - 1;
  Result.LineDone := Result.LastWord >= LineEnd - 1;
  if Result.LineDone then
  begin
    for I := Result.LastWord + 1 to LineEnd do
      if (D.Marks[I] = MARK_NONE) and (WhisperNormalizeWord(FScript.Lines[L].Words[I -
        FScript.Lines[L].FirstWord]) <> '') then
        D.Marks[I] := MARK_MISSING;
    FPos := TokenOfWord(LineEnd + 1);
  end
  else
    FPos := TokenOfWord(Result.LastWord + 1);
  // the extra words heard, kept with the line the match ends in
  for I := 0 to High(Result.Extra) do
  begin
    SetLength(D.LineExtra[L], Length(D.LineExtra[L]) + 1);
    D.LineExtra[L][High(D.LineExtra[L])] := Result.Extra[I];
  end;
end;

procedure TWhisperScriptFollower.MoveTo(ALine: Integer);
begin
  if ALine < 0 then
    ALine := 0;
  if ALine >= Length(FScript.Lines) then
    FPos := TokenOfWord(FScript.WordCount)
  else
    FPos := TokenOfWord(FScript.Lines[ALine].FirstWord);
end;

function TWhisperScriptFollower.Position: Integer;
var
  D: TFollowData;
begin
  D := TFollowData(FData);
  if FPos >= D.Tokens.Count then
    Result := FScript.WordCount
  else
    Result := D.Tokens.Word[FPos];
end;

function TWhisperScriptFollower.CurrentLine: Integer;
begin
  if Position >= FScript.WordCount then
    Result := Length(FScript.Lines)
  else
    Result := FScript.LineOfWord(Position);
end;

function TWhisperScriptFollower.NextWords(ACount: Integer): string;
var
  W, L, N: Integer;
begin
  Result := '';
  W := Position;
  N := 0;
  while (W < FScript.WordCount) and (N < ACount) do
  begin
    L := FScript.LineOfWord(W);
    if Result <> '' then
      Result := Result + ' ';
    Result := Result + FScript.Lines[L].Words[W - FScript.Lines[L].FirstWord];
    Inc(W);
    Inc(N);
  end;
end;

function TWhisperScriptFollower.LineCheck(ALine: Integer): TWhisperLineCheck;
var
  D: TFollowData;
  W, Hearable: Integer;
begin
  D := TFollowData(FData);
  Result := Default(TWhisperLineCheck);
  if (ALine < 0) or (ALine > High(FScript.Lines)) then
    Exit;
  Result.Words := Copy(FScript.Lines[ALine].Words);
  SetLength(Result.Matches, Length(Result.Words));
  Hearable := 0;
  for W := 0 to High(Result.Words) do
  begin
    if WhisperNormalizeWord(Result.Words[W]) = '' then
    begin
      Result.Matches[W] := wlmNone;
      Continue;
    end;
    Inc(Hearable);
    case D.Marks[FScript.Lines[ALine].FirstWord + W] of
      MARK_EXACT:
        begin
          Result.Matches[W] := wlmExact;
          Inc(Result.Exact);
        end;
      MARK_SIMILAR:
        begin
          Result.Matches[W] := wlmSimilar;
          Inc(Result.Similar);
        end;
    else
      Result.Matches[W] := wlmMissing;
      Inc(Result.Missing);
    end;
  end;
  Result.Extra := Copy(D.LineExtra[ALine]);
  if Hearable > 0 then
  begin
    Result.Score := (Result.Exact + Result.Similar / 2 - LINE_EXTRA_PENALTY * Length(Result.Extra)) / Hearable;
    if Result.Score < 0 then
      Result.Score := 0;
  end;
end;

end.
