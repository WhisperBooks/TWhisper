{ WhisperConsole - console demo and smoke test of the whisper.cpp binding,
  without the component (TWhisperLib, TWhisperModel, TWhisperParams,
  TWhisperRun directly).

  Usage:
    WhisperConsole <model.bin> <audio> [language] [--translate] [--device NAME] [--tokens]
                   [--words] [--labels FILE] [--json FILE] [--no-dtw] [--no-flash] [--no-context]
                   [--prompt TEXT] [--carry-prompt] [--align BOOK.txt] [--align-labels FILE]
                   [--chapters] [--ffmpeg FOLDER] [--no-fill-gaps]
                   [--align-words WORDS.txt] [--timings FILE]
    WhisperConsole --from-json FILE [--align BOOK.txt | --align-words WORDS.txt]
                   [--align-labels FILE] [--timings FILE] [--labels FILE]
                                      (a transcription saved with --json, aligned
                                      again without transcribing: no model needed)
    WhisperConsole <model.bin> <clip> [language] --clip [--prompt TEXT] [--words]
    WhisperConsole <model.bin> <clip> [language] --check-line TEXT [--prompt TEXT] [--words]
                                      (a short clip, at most 30 s: what was heard,
                                      and with --check-line how well TEXT was said)
    WhisperConsole --check-line TEXT --heard TEXT
                                      (the comparison alone: no model needed)
    WhisperConsole <model.bin> [language] --listen [--mic NAME|N] [--check-line TEXT]
                   [--prompt TEXT] [--words] [--follow SCRIPT.txt [--part NAME] [--from N]]
                                      (live: each utterance from the microphone,
                                      transcribed when the speaker pauses)
    WhisperConsole --mics             (the microphones: no model needed)
    WhisperConsole --check            (library + layout check, device list)
    WhisperConsole --bench <model.bin> <audio.wav> [language] [--seconds N|all]
                   [--devices CUDA0,Vulkan0] [--runs N] [--threads N] [--also <model2.bin>]...
                                      (time every model on every device, report the fastest)
  --device / --devices take names from the device list ('CPU', 'CUDA0', 'Vulkan0', ...).
  --seconds: audio per timed run (default 30; 0 or all = the whole file).
  --bench-start S: time from S seconds. Default: a stretch chosen to be
           speech all through, never within 30 s of either end (Whisper
           skips a LibriVox intro; the middle may be a gap); each result
           prints where it timed and how much of it had sound.
  --threads: CPU threads (benchmark CPU device default: every logical processor;
             transcription default: whisper.cpp's, at most 4).
  --runs: timed runs per model and device; the median counts.
  --words: word timings - the model is loaded with DTW (alignment heads from
           the model file, flash attention off) and the words are printed.
  --labels FILE: write the words as an Audacity label track (implies --words):
           in Audacity (3: File > Import > Labels; 4: File > Import), to check by ear.
  --json FILE: write segments and words as JSON (implies --words).
  --no-dtw: word times from whisper.cpp's token time stamps instead of DTW
           (to compare the two).
  --no-flash: flash attention off (DTW turns it off anyway): to tell a
           difference caused by DTW from one caused by the other arithmetic.
  --no-context: do not condition each 30 s window on the text before it
           (OpenAI's condition_on_previous_text = False): stops a mistake
           from repeating window after window, at some cost in consistency.
  --prompt TEXT: initial prompt (vocabulary, names, and the style of the
           text: a punctuated, capitalised prompt keeps the punctuation).
  --carry-prompt: repeat the prompt in every 30 s window (with --no-context
           it keeps the punctuation the windows would otherwise lose).
  --align BOOK.txt: align the words with the text of record (a UTF-8 plain
           text, e.g. a Project Gutenberg .txt; implies --words) and report
           the stretches not spoken, not heard clearly (interpolated) and not heard
           at all (the transcript is silent there: check by ear).
  --align-labels FILE: Audacity labels of the BOOK's words with their times
           (interpolated ones marked '?') and a label at every stretch not
           spoken - to check them by ear (proof-listening).
  --align-words WORDS.txt: align with an EPUB's words instead: the list
           EpubConsole <book.epub> --words writes (number, document, role,
           text - tab separated); words of the contents page (role nav) are
           left out. Reports give the EPUB's word numbers.
  --timings FILE: with --align-words, the timed words for EpubConsole
           <book.epub> --overlay FILE OUT.epub: one line per word, "number
           start end audio" - seconds in that audio file, audio = the
           file's number; the files are listed first ("# audio N: path").
           Words not spoken or not heard get no line (no clip).
  --from-json FILE: read a transcription written by --json (with its
           parts) instead of transcribing: align it again - another book,
           a newer aligner - in seconds; no model or whisper.cpp needed.
  <audio>: a file, a folder (every audio file in it, in natural order:
           chapter2 before chapter10) or a playlist (.m3u, .m3u8, .txt).
           .wav files are read directly; anything else (.m4b, .m4a, .mp3,
           .flac, .ogg, .opus, ...) through FFmpeg's shared libraries.
           Several files are transcribed one at a time on one joined time
           line; --json then lists the parts (file, title, offset) and
           --labels writes one label track per file (NAME-01.txt, ...).
  --chapters: also split files with chapters (an M4B) into their chapters:
           one chapter in memory at a time.
  --ffmpeg FOLDER: where FFmpeg's libraries are (default: next to the
           executable, the system search path, then whisper.dll's folder).
  --no-fill-gaps: skip the second pass. By default segments that loop
           (a phrase three times or more) or only repeat the prompt are
           taken out and words stretched over 4 s cut, then every stretch
           of 3 s or more without words that has sound in it (whisper.cpp
           sometimes ends a 30 s window early and skips the rest) is
           transcribed again and put in place; each one is logged.
  --clip: transcribe <clip> (one file, at most 30 s) as a short clip:
           greedy, one window, no temperature fallback; a clip with under
           0.15 s of sound is reported silent without running the model, one
           under 1.2 s is padded with silence (whisper.cpp gives nothing for
           under a second). --prompt here is words to expect (names), not
           the line itself. --words also times its words.
  --check-line TEXT: --clip, then compare what was heard with TEXT: each
           word exact, similar or missing, the words heard beyond it, a score
           from 0 to 1 (line learning, a spoken answer).
  --heard TEXT: with --check-line, compare with TEXT instead of a clip.
  --listen: listen to the microphone until Enter: each utterance (cut at
           a pause of 0.7 s; at most 29 s) is transcribed as a --clip and
           printed with its start and length; with --check-line every
           utterance is compared with TEXT. Needs the whispercapture library
           (native/whispercapture) next to the program or beside whisper.dll.
  --mic NAME|N: the microphone (--mics lists them; a number, a name or part
           of one); default: the system's.
  --mics: list the microphones and the audio system.
  --follow SCRIPT.txt: with --listen, follow a reading of a script (a
           Project Gutenberg play, or "NAME: speech" lines, or plain
           paragraphs): each utterance is found in the script - its line,
           lines skipped or said again, a jump - and each line finished is
           scored, its missed and added words listed. After 3 s of quiet the
           next words are prompted.
  --part NAME: with --follow, the part being learned: the other parts'
           lines are shown as cues (where an app would play them) and the
           part's own are hidden until said.
  --from N: with --follow, start at speech N (--follow lists the scenes'
           first speeches).
  An argument starting with '-' that is not an option above is an error (it
  used to be taken as the language).

  It logs every step with its values: library file and version, system info,
  the layout check, the model, the audio as read, each segment as it
  arrives, and the result. Run it first on a new platform: a wrong record
  layout or calling convention shows up here before any GUI is involved.

  Like any user project it lists only its own sources: the library comes
  from the runtime package WhisperAPI (Delphi's Dcp folder) - build it first. }
program WhisperConsole;

{$APPTYPE CONSOLE}

uses
  SysUtils,
  Classes,
  StrUtils,
  DateUtils,
  // the library: DCUs of the runtime package WhisperAPI (Delphi's Dcp folder)
  Whisper.Types,
  Whisper.API,
  Whisper.Audio,
  Whisper.Words,
  Whisper.Align,
  Whisper.Core,
  Whisper.AudioSet,
  Whisper.Capture,
  // FFmpeg: DCUs of TFFMpegAPI's runtime package FFmpegAPI (installed separately)
  FFmpeg.API;

type
  { Event handlers of the run and the library log. }
  TConsoleHandler = class
  public
    { Print the tokens of each segment (--tokens). }
    ShowTokens: Boolean;
    { Added to printed segment times (10 ms units): the start of the
      chapter being transcribed. }
    Offset: Int64;
    { --listen with --check-line: the line each utterance is compared with. }
    ListenLine: string;
    { --listen with --words: print each utterance's words. }
    ListenWords: Boolean;
    { --follow: the follower (nil without). }
    Follower: TWhisperScriptFollower;
    { --part: the part being learned ('' = none). }
    Part: string;
    { Prints a segment as it arrives. }
    procedure Segment(Sender: TObject; const ASegment: TWhisperSegment);
    { Prints the progress in steps. }
    procedure Progress(Sender: TObject; AProgress: Integer);
    { Prints warnings and errors of the library. }
    procedure Log(Sender: TObject; ALevel: TWhisperLogLevel; const AText: string);
    { Prints the model and device a benchmark is about to time. }
    procedure BenchDevice(Sender: TObject; const AModelFile: string; const ADevice: TWhisperDevice);
    { Prints one benchmark result. }
    procedure BenchResult(Sender: TObject; const AResult: TWhisperBenchmarkResult);
    { Prints an utterance heard by --listen (the listener's thread). }
    procedure Heard(Sender: TObject; const AHeard: TWhisperHeard);
    { Prints that speech started (--listen). }
    procedure SpeechStart(Sender: TObject; AStartSeconds: Double);
    { Prints why listening stopped (--listen). }
    procedure ListenError(Sender: TObject; const AMessage: string);
    { Prints an utterance the detector dropped (--listen). }
    procedure Dropped(Sender: TObject; const ADropped: TWhisperDroppedUtterance);
    { Prompts the next words after a quiet (--follow). }
    procedure Quiet(Sender: TObject; AQuietSeconds: Double);
    { Finds what was heard in the script and prints where (--follow). }
    procedure Follow(const AText: string);
    { With --part: shows the other parts' lines as cues up to the part's
      next line (--follow). }
    procedure CueToPart;
  end;

const
  { Progress is printed every this many percent. }
  PROGRESS_STEP = 10;
  { Shortest stretch reported by --align, words. }
  ALIGN_REPORT_MIN_WORDS = 3;
  { Most book words quoted per reported stretch. }
  ALIGN_QUOTE_WORDS = 12;
  { The delivery this console comes from (zip number): printed first, so a
    log shows which build made it. Bumped with every zip that changes the
    library or the console. }
  CONSOLE_DELIVERY = 38;
  { Learned habits listed by --align. }
  ALIGN_LEARNED_SHOWN = 20;
  { Marks an interpolated book word in the --align-labels file. }
  INTERPOLATED_MARK = ' ?';

{ Reads an EPUB's word list (EpubConsole --words: number, document, role,
  text - tab separated): AWords the texts, ANumbers their numbers. Words of
  the contents page (role nav) are left out: never read aloud, and a
  chapter list would match chapter titles away from their chapters. }
procedure LoadWordList(const AFileName: string; out AWords: TWhisperStringArray; out ANumbers: TWhisperIndexArray);
var
  Lines, Fields: TStringList;
  I, N: Integer;
begin
  AWords := nil;
  ANumbers := nil;
  Lines := TStringList.Create;
  Fields := TStringList.Create;
  try
    Lines.Text := WhisperLoadTextFile(AFileName);
    Fields.Delimiter := #9;
    Fields.StrictDelimiter := True;
    SetLength(AWords, Lines.Count);
    SetLength(ANumbers, Lines.Count);
    N := 0;
    for I := 0 to Lines.Count - 1 do
    begin
      Fields.DelimitedText := Lines[I];
      if (Fields.Count < 4) or (StrToIntDef(Fields[0], 0) < 1) then
        Continue;
      if Fields[2] = 'nav' then
        Continue;
      AWords[N] := Fields[3];
      ANumbers[N] := StrToInt(Fields[0]);
      Inc(N);
    end;
    SetLength(AWords, N);
    SetLength(ANumbers, N);
    if N = 0 then
      raise EWhisperError.CreateFmt('%s holds no words (expected EpubConsole --words output)', [AFileName]);
  finally
    Fields.Free;
    Lines.Free;
  end;
end;

{ Writes the timed EPUB words for EpubConsole --overlay: "# audio N: path"
  for each file, then "number start end audio" per word with a time
  (exact, similar, interpolated, moved), in seconds of its file. }
procedure WriteTimings(const AFileName: string; const AWords: TWhisperStringArray;
  const ANumbers: TWhisperIndexArray; const AJoined: TWhisperAlignedWordArray;
  const AParts: TWhisperAudioPartArray; const ASingleFile: string);
var
  Out, Files: TStringList;
  I, F: Integer;
  FS: TFormatSettings;
  Times: TWhisperFileTimeArray;
begin
  FS := FormatSettings;
  FS.DecimalSeparator := '.';
  Out := TStringList.Create;
  Files := WhisperPartFiles(AParts);
  try
    // one file: its name; none known ('' - a JSON of one file names no
    // audio) leaves the audio to EpubConsole's --audio / --book-audio
    if Files.Count = 0 then
    begin
      if ASingleFile <> '' then
        Files.Add(ExpandFileName(ASingleFile))
      else
        Files.Add('');
    end;
    Out.Add('# EPUB word timings from WhisperConsole: number start end audio (seconds in that file)');
    Out.Add('# for: EpubConsole <book.epub> --overlay THIS-FILE OUT.epub');
    for F := 0 to Files.Count - 1 do
      if Files[F] <> '' then
        Out.Add(Format('# audio %d: %s', [F + 1, Files[F]]))
      else
        Out.Add(Format('# audio %d not known (the JSON names no file): give EpubConsole --audio FILE or ' +
          '--book-audio PATH', [F + 1]));
    // each word in the file it starts in (the shared library routine)
    Times := WhisperWordFileTimes(AJoined, AParts, Files);
    for I := 0 to High(Times) do
      Out.Add(Format('%d %.3f %.3f %d', [ANumbers[Times[I].Word], Times[I].StartTime, Times[I].EndTime,
        Times[I].FileIndex + 1], FS));
    WhisperSaveTextFile(AFileName, Out.Text);
    WriteLn(Format('%d timed EPUB word(s) of %d written to %s (%d audio file(s))', [Length(Times), Length(AWords),
      AFileName, Files.Count]));
  finally
    Files.Free;
    Out.Free;
  end;
end;

{ Aligns the words of R with the text of ABookFile (a plain text, or with
  AWordList an EPUB's word list), prints the figures and the stretches not
  spoken / not heard clearly, writes the book's words as Audacity labels
  to ALabelsFile and the timed EPUB words to ATimingsFile (when not '').
  AParts: the recording's parts (empty for one file, ASingleFile). }
procedure ReportAlignment(const ABookFile: string; AWordList: Boolean; const ALabelsFile, ATimingsFile: string;
  const R: TWhisperTranscription; const AParts: TWhisperAudioPartArray; const ASingleFile: string);
var
  Book, Given: TWhisperStringArray;
  Numbers, Map: TWhisperIndexArray;
  Aligned, Joined: TWhisperAlignedWordArray;
  Stats: TWhisperAlignStats;
  Regions: TWhisperAlignRegionArray;
  Labels: TWhisperWordArray;
  I, K, N: Integer;
  Quote, Where, Range: string;
begin
  if AWordList then
  begin
    LoadWordList(ABookFile, Given, Numbers);
    // a word of the EPUB may hold dashes: the aligner gets its parts
    Book := WhisperSplitBookWords(Given, Map);
  end
  else
  begin
    Book := WhisperSplitText(WhisperLoadTextFile(ABookFile));
    Map := nil;
    Numbers := nil;
  end;
  Aligned := WhisperAlignText(Book, R.Words, Stats);
  WriteLn(Format('Aligned with %s: %d book words - %d exact, %d similar, %d interpolated, %d not spoken, ' +
    '%d not heard, %d moved (reading speed %.2f words/s, %d anchors, %d pass(es), %d stray match(es) dropped)',
    [ABookFile, Stats.BookWords, Stats.Exact, Stats.Similar, Stats.Interpolated, Stats.NotSpoken,
     Stats.NotHeard, Stats.Moved, Stats.WordsPerSecond, Stats.Anchors, Stats.Passes, Stats.Isolated]));
  if Length(Stats.Learned) > 0 then
  begin
    Quote := '';
    for I := 0 to High(Stats.Learned) do
      if I < ALIGN_LEARNED_SHOWN then
        Quote := Quote + IfThen(I > 0, ', ', '') + Stats.Learned[I];
    if Length(Stats.Learned) > ALIGN_LEARNED_SHOWN then
      Quote := Quote + ', ...';
    WriteLn(Format('  learned %d habit(s) of the recogniser (book=heard), %d word(s) paired through them: %s',
      [Length(Stats.Learned), Stats.LearnedWords, Quote]));
  end;
  Regions := WhisperAlignRegions(Aligned, ALIGN_REPORT_MIN_WORDS);
  for I := 0 to High(Regions) do
  begin
    Quote := '';
    for K := Regions[I].First to Regions[I].Last do
      if K - Regions[I].First < ALIGN_QUOTE_WORDS then
        Quote := Quote + ' ' + Book[K];
    if Regions[I].Last - Regions[I].First >= ALIGN_QUOTE_WORDS then
      Quote := Quote + ' ...';
    if Regions[I].Time < 0 then
      Where := 'start'
    else
      Where := WhisperTimeToStr(Regions[I].Time);
    if AWordList then
      Range := Format('EPUB words %d-%d', [Numbers[Map[Regions[I].First]], Numbers[Map[Regions[I].Last]]])
    else
      Range := Format('book words %d-%d', [Regions[I].First, Regions[I].Last]);
    WriteLn(Format('  %s  %s, %s:%s', [Where, WhisperAlignMatchName(Regions[I].Match), Range, Quote]));
  end;
  if ATimingsFile <> '' then
  begin
    if not AWordList then
      raise EWhisperError.Create('--timings needs the EPUB''s words (--align-words), not a plain text');
    Joined := WhisperJoinAligned(Aligned, Map, Length(Given));
    WriteTimings(ATimingsFile, Given, Numbers, Joined, AParts, ASingleFile);
  end;
  if ALabelsFile = '' then
    Exit;
  Labels := nil;
  SetLength(Labels, Length(Book) + Length(Regions));
  N := 0;
  for I := 0 to High(Book) do
    if Aligned[I].T0 >= 0 then
    begin
      Labels[N].Text := Book[I];
      if Aligned[I].Match in [wamInterpolated, wamNotHeard] then
        Labels[N].Text := Labels[N].Text + INTERPOLATED_MARK;
      Labels[N].T0 := Aligned[I].T0;
      Labels[N].T1 := Aligned[I].T1;
      Inc(N);
    end;
  for I := 0 to High(Regions) do
    if (Regions[I].Match = wamNotSpoken) and (Regions[I].Time >= 0) then
    begin
      Labels[N].Text := Format('NOT SPOKEN: book words %d-%d', [Regions[I].First, Regions[I].Last]);
      Labels[N].T0 := Regions[I].Time;
      Labels[N].T1 := Regions[I].Time;
      Inc(N);
    end
    else if Regions[I].Match = wamNotHeard then
    begin
      Labels[N].Text := Format('NOT HEARD (check by ear): book words %d-%d', [Regions[I].First,
        Regions[I].Last]);
      Labels[N].T0 := Regions[I].Time;
      Labels[N].T1 := Regions[I].Time;
      Inc(N);
    end;
  SetLength(Labels, N);
  WhisperSaveTextFile(ALabelsFile, WhisperWordsToLabels(Labels));
  WriteLn('Book word labels written to ', ALabelsFile);
end;

{ Loads FFmpeg from AFolder; with AFolder = '' from the executable's folder
  or the system search path, then from whisper.dll's folder AFallback. }
function OpenFFmpeg(const AFolder, AFallback: string): TFFmpegLibrary;
var
  First: string;
begin
  if AFolder <> '' then
    Exit(TFFmpegLibrary.Create(AFolder));
  try
    Result := TFFmpegLibrary.Create('');
  except
    on E: EFFmpegError do
    begin
      if AFallback = '' then
        raise;
      First := E.Message;
      try
        Result := TFFmpegLibrary.Create(AFallback);
      except
        on E2: EFFmpegError do
          raise EFFmpegError.Create(First + sLineBreak + E2.Message);
      end;
    end;
  end;
end;

{ Takes out loops, prompt echoes and stretched words, runs the second pass
  over the gaps of AResult (ASamples, which start at AOffset s of the
  file) and logs what it did. }
procedure FillAndReport(ARun: TWhisperRun; const ASamples: TWhisperSamples;
  var AResult: TWhisperTranscription; AOffset: Double; const APrompt: string);
var
  Gaps: TWhisperGapArray;
  Clean: TWhisperCleanStats;
  I, Again, Added: Integer;
  Ofs: Int64;
begin
  Clean := WhisperCleanTranscription(AResult, APrompt);
  if Clean.Loops + Clean.PromptEchoes + Clean.LongWords > 0 then
    WriteLn(Format('Cleaned: %d looping segment(s), %d prompt echo(es) taken out, %d stretched word(s) cut',
      [Clean.Loops, Clean.PromptEchoes, Clean.LongWords]));
  Gaps := ARun.FillGaps(ASamples, AResult);
  Ofs := Round(AOffset * WHISPER_TICKS_PER_SECOND);
  Again := 0;
  Added := 0;
  for I := 0 to High(Gaps) do
    if Gaps[I].Transcribed then
    begin
      Inc(Again);
      Inc(Added, Gaps[I].Words);
      WriteLn(Format('  gap %s --> %s (%.1f s, %.0f%% sound): %d word(s) found%s', [WhisperTimeToStr(Gaps[I].T0 + Ofs),
        WhisperTimeToStr(Gaps[I].T1 + Ofs), (Gaps[I].T1 - Gaps[I].T0) / WHISPER_TICKS_PER_SECOND,
        Gaps[I].Voiced * 100, Gaps[I].Words, IfThen(Gaps[I].Retried, ' (tried again without the prompt)', '')]));
    end;
  WriteLn(Format('Second pass: %d gap(s) of 3 s or more, %d with sound transcribed again, %d word(s) added',
    [Length(Gaps), Again, Added]));
end;

{ Writes an Audacity label track per audio file of AParts (ABase-01.txt,
  ...), the words' times moved from the joined time line to that file's. }
procedure WriteFileLabels(const ABase: string; const AParts: TWhisperAudioPartArray; const AWords: TWhisperWordArray);
var
  F, I, P, N: Integer;
  Own: TWhisperWordArray;
  Shift: Int64;
  Name: string;
  Files: TStringList;
begin
  Files := WhisperPartFiles(AParts);
  try
    for F := 0 to Files.Count - 1 do
    begin
      Own := nil;
      N := 0;
      for I := 0 to High(AWords) do
      begin
        // the part the word starts in
        P := WhisperPartAt(AParts, AWords[I].T0);
        if AParts[P].FileName <> Files[F] then
          Continue;
        Shift := Round((AParts[P].Start - AParts[P].Offset) * WHISPER_TICKS_PER_SECOND);
        SetLength(Own, N + 1);
        Own[N] := AWords[I];
        Inc(Own[N].T0, Shift);
        Inc(Own[N].T1, Shift);
        Inc(N);
      end;
      Name := ChangeFileExt(ABase, '') + Format('-%.2d', [F + 1]) + ExtractFileExt(ABase);
      WhisperSaveTextFile(Name, WhisperWordsToLabels(Own));
      WriteLn(Format('Audacity labels of %s written to %s', [ExtractFileName(Files[F]), Name]));
    end;
  finally
    Files.Free;
  end;
end;

{ A number given on the command line: always with '.' as the decimal
  separator, whatever the system's is ('12.5' raised where it is a comma).
  @raises(EConvertError when AText is not a number.) }
function ArgFloat(const AText: string): Double;
var
  FS: TFormatSettings;
begin
  FS := FormatSettings;
  FS.DecimalSeparator := '.';
  Result := StrToFloat(AText, FS);
end;

{ True when AFileName is read without FFmpeg. }
function IsWav(const AFileName: string): Boolean;
begin
  Result := SameText(ExtractFileExt(AFileName), '.wav');
end;

{ Prints how AHeard says the line AExpected (--check-line). }
procedure PrintLineCheck(const AExpected, AHeard: string);
var
  C: TWhisperLineCheck;
  I: Integer;
begin
  C := WhisperCheckLine(AExpected, AHeard);
  WriteLn(Format('Line: "%s"', [AExpected]));
  WriteLn(Format('Heard: "%s"', [AHeard]));
  WriteLn(Format('Score %.2f: %d exact, %d similar, %d missing, %d extra', [C.Score, C.Exact, C.Similar,
    C.Missing, Length(C.Extra)]));
  for I := 0 to High(C.Words) do
    if C.Matches[I] <> wlmNone then
      WriteLn(Format('  %-8s %s', [WhisperLineMatchName(C.Matches[I]), C.Words[I]]));
  for I := 0 to High(C.Extra) do
    WriteLn(Format('  %-8s %s', ['extra', C.Extra[I]]));
end;

{ Transcribes a short clip (--clip, --check-line) and prints what was heard;
  with ALine, how well that line was said. }
procedure RunClip(AModel: TWhisperModel; const ASamples: TWhisperSamples; const ALanguage, APrompt: string;
  AWords: Boolean; const ALine: string);
var
  Clip: TWhisperClip;
  I: Integer;
begin
  Clip := WhisperTranscribeClip(AModel, ASamples, ALanguage, APrompt, AWords);
  WriteLn(Format('Clip: %.2f s, %.2f s of sound', [WhisperSamplesSeconds(ASamples), Clip.SoundSeconds]));
  if Clip.Silent then
    WriteLn('Silent: nothing to transcribe (the model was not run)')
  else
  begin
    WriteLn(Format('Result %d (%s), language %s, %d ms', [Clip.Transcription.ResultCode,
      WhisperResultText(Clip.Transcription.ResultCode), Clip.Transcription.LanguageCode,
      Clip.Transcription.ElapsedMs]));
    WriteLn(Format('Heard: "%s"', [Clip.Text]));
    if AWords then
      for I := 0 to High(Clip.Transcription.Words) do
        WriteLn(Format('  [%s --> %s] p=%.3f  %s', [WhisperTimeToStr(Clip.Transcription.Words[I].T0),
          WhisperTimeToStr(Clip.Transcription.Words[I].T1), Clip.Transcription.Words[I].Probability,
          Clip.Transcription.Words[I].Text]));
  end;
  if ALine <> '' then
    PrintLineCheck(ALine, Clip.Text);
end;

{ Loads the capture library: from AFolder (beside whisper.dll) first, then
  next to the program and the system's search path. Prints where from. }
function LoadCapture(const AFolder: string): TWhisperCaptureLib;
begin
  Result := TWhisperCaptureLib.Load(AFolder);
  WriteLn(Format('Capture library %s (miniaudio %s)', [Result.FileName, Result.MiniaudioVersion]));
end;

{ Lists the microphones (--mics). }
procedure ListMics(ALib: TWhisperCaptureLib);
var
  Devs: TWhisperCaptureDeviceArray;
  I: Integer;
begin
  Devs := ALib.Devices;
  WriteLn(Format('Microphones (%s): %d', [ALib.BackendName, Length(Devs)]));
  for I := 0 to High(Devs) do
    WriteLn(Format('  %d  %s%s', [Devs[I].Index, Devs[I].Name, IfThen(Devs[I].IsDefault, '  (default)', '')]));
end;

{ Listens until Enter (--listen): each utterance printed by AHandler. }
procedure RunListen(AModel: TWhisperModel; ALib: TWhisperCaptureLib; AHandler: TConsoleHandler;
  const AMic, ALanguage, APrompt: string; AWords: Boolean);
var
  Listener: TWhisperListener;
  Index: Integer;
begin
  Index := ALib.FindDevice(AMic);
  if Index = -2 then
    raise EWhisperError.CreateFmt('No microphone "%s" (--mics lists them)', [AMic]);
  Listener := TWhisperListener.Create(AModel, ALib);
  try
    Listener.DeviceIndex := Index;
    Listener.Language := ALanguage;
    Listener.Prompt := APrompt;
    Listener.Words := AWords;
    Listener.OnHeard := AHandler.Heard;
    Listener.OnSpeechStart := AHandler.SpeechStart;
    Listener.OnError := AHandler.ListenError;
    Listener.OnDropped := AHandler.Dropped;
    Listener.OnQuiet := AHandler.Quiet;
    Listener.Start;
    // the rate the audio system hands over (Windows may convert before)
    WriteLn(Format('Listening (%s, device %s, %d Hz from the audio system) - press Enter to stop',
      [ALib.BackendName, IfThen(Index < 0, 'default', IntToStr(Index)), Listener.DeviceRate]));
    AHandler.CueToPart;
    ReadLn;
    Listener.Stop;
    if Listener.Dropped > 0 then
      WriteLn(Format('WARNING: %.1f s of audio lost (not read in time: the model is too slow for live use)',
        [Listener.Dropped / WHISPER_SAMPLE_RATE]));
    WriteLn('Stopped');
  finally
    Listener.Free;
  end;
end;

procedure TConsoleHandler.Segment(Sender: TObject; const ASegment: TWhisperSegment);
var
  I: Integer;
begin
  WriteLn(Format('[%s --> %s] %s', [WhisperTimeToStr(ASegment.T0 + Offset),
    WhisperTimeToStr(ASegment.T1 + Offset), Trim(ASegment.Text)]));
  if ShowTokens then
    for I := 0 to High(ASegment.Tokens) do
      if not ASegment.Tokens[I].Special then
        WriteLn(Format('    token %d %-16s p=%.3f t0=%d t1=%d dtw=%d', [ASegment.Tokens[I].Id,
          '"' + ASegment.Tokens[I].Text + '"', ASegment.Tokens[I].Probability,
          ASegment.Tokens[I].T0, ASegment.Tokens[I].T1, ASegment.Tokens[I].TDtw]));
end;

procedure TConsoleHandler.Progress(Sender: TObject; AProgress: Integer);
begin
  if AProgress mod PROGRESS_STEP = 0 then
  begin
    // both streams are buffered when redirected: flush them so a log of
    // both keeps the order
    Flush(Output);
    WriteLn(ErrOutput, Format('progress %d%%', [AProgress]));
    Flush(ErrOutput);
  end;
end;

procedure TConsoleHandler.Log(Sender: TObject; ALevel: TWhisperLogLevel; const AText: string);
begin
  if ALevel in [wllWarn, wllError] then
  begin
    Flush(Output);
    WriteLn(ErrOutput, 'whisper: ' + AText);
    Flush(ErrOutput);
  end;
end;

procedure TConsoleHandler.BenchDevice(Sender: TObject; const AModelFile: string;
  const ADevice: TWhisperDevice);
begin
  WriteLn('Timing ', ExtractFileName(AModelFile), ' on ', WhisperDeviceText(ADevice), ' ...');
end;

procedure TConsoleHandler.BenchResult(Sender: TObject; const AResult: TWhisperBenchmarkResult);
begin
  if AResult.Ok then
    WriteLn(Format('  %s on %s: %.2fx real time (load %d ms, warm-up %d ms, %.1f s of audio in %d ms%s, %d threads)',
      [ExtractFileName(AResult.ModelFile), AResult.Device.Name, AResult.Speed, AResult.LoadMs, AResult.WarmupMs,
       AResult.AudioSeconds, AResult.RunMs, IfThen(AResult.Runs > 1, Format(' - median of %d runs', [AResult.Runs]), ''),
       AResult.Threads]), sLineBreak,
      Format('    from %s, %.0f %% sound: "', [WhisperTimeToStr(Round(AResult.StartSeconds * 100)),
       AResult.SpeechShare * 100]), Copy(AResult.Text, 1, 100), '"')
  else
    WriteLn(Format('  %s on %s FAILED: %s', [ExtractFileName(AResult.ModelFile), AResult.Device.Name,
      AResult.ErrorMessage]));
end;

procedure TConsoleHandler.Heard(Sender: TObject; const AHeard: TWhisperHeard);
var
  I: Integer;
begin
  WriteLn(Format('[%s] %.1f s%s%s: "%s"', [WhisperTimeToStr(Round(AHeard.Utterance.StartSeconds * 100)),
    Length(AHeard.Utterance.Samples) / WHISPER_SAMPLE_RATE, IfThen(AHeard.Utterance.Continued, ', goes on', ''),
    IfThen(AHeard.Utterance.CutOff, ', cut at the limit', ''), AHeard.Clip.Text]));
  if ListenWords then
    for I := 0 to High(AHeard.Clip.Transcription.Words) do
      WriteLn(Format('    [%s --> %s] p=%.3f  %s', [WhisperTimeToStr(AHeard.Clip.Transcription.Words[I].T0),
        WhisperTimeToStr(AHeard.Clip.Transcription.Words[I].T1), AHeard.Clip.Transcription.Words[I].Probability,
        AHeard.Clip.Transcription.Words[I].Text]));
  if ListenLine <> '' then
    PrintLineCheck(ListenLine, AHeard.Clip.Text);
  if Follower <> nil then
    Follow(AHeard.Clip.Text);
end;

procedure TConsoleHandler.SpeechStart(Sender: TObject; AStartSeconds: Double);
begin
  WriteLn(Format('[%s] speech...', [WhisperTimeToStr(Round(AStartSeconds * 100))]));
end;

procedure TConsoleHandler.ListenError(Sender: TObject; const AMessage: string);
begin
  WriteLn(ErrOutput, 'Listening stopped: ', AMessage);
end;

procedure TConsoleHandler.Dropped(Sender: TObject; const ADropped: TWhisperDroppedUtterance);
begin
  if ADropped.Reason = wdrSteady then
    WriteLn(Format('[%s] dropped: %.1f s as steady as a machine (a fan?)', [WhisperTimeToStr(Round(
      ADropped.StartSeconds * 100)), ADropped.Seconds]))
  else
    WriteLn(Format('[%s] dropped: %.2f s of sound (too short: a click, a rustle?)', [WhisperTimeToStr(Round(
      ADropped.StartSeconds * 100)), ADropped.SpeechSeconds]));
end;

procedure TConsoleHandler.Quiet(Sender: TObject; AQuietSeconds: Double);
var
  Next: string;
begin
  if Follower = nil then
    Exit;
  Next := Follower.NextWords(4);
  if Next = '' then
    Exit;
  if (Part = '') or Follower.Script.IsPart(Follower.CurrentLine, Part) then
    WriteLn(Format('  prompt (after %.0f s): "%s ..."', [AQuietSeconds, Next]));
end;

procedure TConsoleHandler.CueToPart;
var
  L: Integer;
begin
  if (Follower = nil) or (Part = '') then
    Exit;
  L := Follower.CurrentLine;
  while (L < Length(Follower.Script.Lines)) and not Follower.Script.IsPart(L, Part) do
  begin
    WriteLn(Format('  cue %d %s: %s', [L, Follower.Script.Lines[L].Speaker, Follower.Script.Lines[L].Text]));
    Inc(L);
  end;
  Follower.MoveTo(L);
  if L < Length(Follower.Script.Lines) then
    WriteLn(Format('  >> %d %s: your line (%d words)', [L, Follower.Script.Lines[L].Speaker,
      Length(Follower.Script.Lines[L].Words)]))
  else
    WriteLn('  (the end of the script)');
end;

procedure TConsoleHandler.Follow(const AText: string);
var
  R: TWhisperFollow;
  C: TWhisperLineCheck;
  I: Integer;
  Missed, Line, Skipped: string;
begin
  R := Follower.Hear(AText);
  if not R.Found then
  begin
    WriteLn(Format('  not in the script near speech %d', [Follower.CurrentLine]));
    Exit;
  end;
  Line := Format('  speech %d', [R.FirstLine]);
  if R.LastLine <> R.FirstLine then
    Line := Line + Format('-%d', [R.LastLine]);
  Line := Line + ' ' + Follower.Script.Lines[R.LastLine].Speaker;
  if R.Jumped then
    Line := Line + ', JUMPED there';
  // speeches passed over (with --part: only the part's own; the others
  // are cues)
  Skipped := '';
  for I := R.SkippedFirstLine to R.SkippedLastLine do
    if (I >= 0) and ((Part = '') or Follower.Script.IsPart(I, Part)) then
      Skipped := Skipped + ' ' + IntToStr(I);
  if Skipped <> '' then
    Line := Line + ', SKIPPED speech(es)' + Skipped;
  if not R.LineDone then
    Line := Line + ' (goes on)';
  WriteLn(Line);
  if not R.LineDone then
    Exit;
  C := Follower.LineCheck(R.LastLine);
  Missed := '';
  for I := 0 to High(C.Words) do
    if C.Matches[I] = wlmMissing then
      Missed := Missed + ' ' + C.Words[I]
    else if C.Matches[I] = wlmSimilar then
      Missed := Missed + ' (' + C.Words[I] + ')';
  WriteLn(Format('  score %.2f: %d exact, %d similar, %d missing, %d extra', [C.Score, C.Exact, C.Similar,
    C.Missing, Length(C.Extra)]));
  if Missed <> '' then
    WriteLn('    missed or changed:', Missed);
  if Length(C.Extra) > 0 then
    WriteLn('    added: ', string.Join(' ', C.Extra));
  CueToPart;
end;

var
  Handler: TConsoleHandler;
  Lib: TWhisperLib;
  Report: TStringList;
  Model: TWhisperModel;
  Params: TWhisperParams;
  Run: TWhisperRun;
  CP: TWhisperContextParams;
  Info: TWhisperWavInfo;
  Samples: TWhisperSamples;
  R: TWhisperTranscription;
  ModelFile, AudioFile, Lang, Arg, DeviceName, LabelsFile, JsonFile: string;
  AlignFile, AlignLabels, Prompt: string;
  TimingsFile, FromJson: string;
  AlignIsWords: Boolean;
  JsonParts: TWhisperAudioPartArray;
  CheckOnly, Translate, Tokens, LayoutOk, Bench, WantWords, NoDtw, NoFlash, NoContext: Boolean;
  CarryPrompt: Boolean;
  BenchSeconds, BenchStart: Double;
  BenchDevices, Threads, Runs: Integer;
  DeviceList: string;
  Picked: TWhisperDeviceArray;
  Names: TStringList;
  Devs: TWhisperDeviceArray;
  Benchmark: TWhisperBenchmark;
  BenchResults: TWhisperBenchmarkArray;
  Best: Integer;
  ExtraModels: TStringList;
  ReadStart: TDateTime;
  I: Integer;
  FFmpegFolder: string;
  ByChapter, FillGaps: Boolean;
  FF: TFFmpegLibrary;
  AudioIn: TWhisperAudioSet;
  AudioFiles: TStringList;
  NeedFF: Boolean;
  PartTitle: string;
  Part: TWhisperTranscription;
  ClipMode: Boolean;
  CheckLine, HeardText: string;
  HeardGiven: Boolean;
  Listen, ListMicsOnly: Boolean;
  MicName: string;
  CapLib: TWhisperCaptureLib;
  FollowFile: string;
  FollowFrom: Integer;
  Script: TWhisperScript;
  PartFound: Boolean;
begin
  ExitCode := 1;
  WriteLn(Format('WhisperConsole, TWhisper delivery %d', [CONSOLE_DELIVERY]));
  ExtraModels := nil;
  FF := nil;
  AudioIn := nil;
  AudioFiles := nil;
  CapLib := nil;
  Script := nil;
  Handler := TConsoleHandler.Create;
  try
    try
      CheckOnly := False;
      Translate := False;
      Tokens := False;
      WantWords := False;
      NoDtw := False;
      NoFlash := False;
      NoContext := False;
      CarryPrompt := False;
      AlignFile := '';
      AlignLabels := '';
      AlignIsWords := False;
      TimingsFile := '';
      FromJson := '';
      Prompt := '';
      LabelsFile := '';
      JsonFile := '';
      Bench := False;
      BenchSeconds := WHISPER_CHUNK_SIZE;
      BenchStart := -1;
      DeviceName := '';
      DeviceList := '';
      Threads := 0;
      Runs := 1;
      ExtraModels := TStringList.Create;
      FFmpegFolder := '';
      ByChapter := False;
      FillGaps := True;
      ModelFile := '';
      AudioFile := '';
      Lang := WHISPER_LANGUAGE_AUTO;
      ClipMode := False;
      CheckLine := '';
      HeardText := '';
      HeardGiven := False;
      Listen := False;
      ListMicsOnly := False;
      MicName := '';
      FollowFile := '';
      FollowFrom := 0;
      I := 1;
      while I <= ParamCount do
      begin
        Arg := ParamStr(I);
        Inc(I);
        if Arg = '--check' then
          CheckOnly := True
        else if Arg = '--translate' then
          Translate := True
        else if Arg = '--bench' then
          Bench := True
        else if (Arg = '--device') and (I <= ParamCount) then
        begin
          DeviceName := ParamStr(I);
          Inc(I);
        end
        else if (Arg = '--also') and (I <= ParamCount) then
        begin
          ExtraModels.Add(ParamStr(I));
          Inc(I);
        end
        else if (Arg = '--seconds') and (I <= ParamCount) then
        begin
          if SameText(ParamStr(I), 'all') then
            BenchSeconds := 0
          else
            BenchSeconds := ArgFloat(ParamStr(I));
          Inc(I);
        end
        else if (Arg = '--bench-start') and (I <= ParamCount) then
        begin
          BenchStart := ArgFloat(ParamStr(I));
          Inc(I);
        end
        else if (Arg = '--devices') and (I <= ParamCount) then
        begin
          DeviceList := ParamStr(I);
          Inc(I);
        end
        else if (Arg = '--threads') and (I <= ParamCount) then
        begin
          Threads := StrToInt(ParamStr(I));
          Inc(I);
        end
        else if (Arg = '--runs') and (I <= ParamCount) then
        begin
          Runs := StrToInt(ParamStr(I));
          Inc(I);
        end
        else if Arg = '--tokens' then
          Tokens := True
        else if Arg = '--words' then
          WantWords := True
        else if Arg = '--no-dtw' then
          NoDtw := True
        else if Arg = '--no-flash' then
          NoFlash := True
        else if Arg = '--no-context' then
          NoContext := True
        else if Arg = '--carry-prompt' then
          CarryPrompt := True
        else if Arg = '--chapters' then
          ByChapter := True
        else if Arg = '--no-fill-gaps' then
          FillGaps := False
        else if (Arg = '--ffmpeg') and (I <= ParamCount) then
        begin
          FFmpegFolder := ParamStr(I);
          Inc(I);
        end
        else if (Arg = '--prompt') and (I <= ParamCount) then
        begin
          Prompt := ParamStr(I);
          Inc(I);
        end
        else if (Arg = '--align') and (I <= ParamCount) then
        begin
          AlignFile := ParamStr(I);
          WantWords := True;
          Inc(I);
        end
        else if (Arg = '--align-words') and (I <= ParamCount) then
        begin
          AlignFile := ParamStr(I);
          AlignIsWords := True;
          WantWords := True;
          Inc(I);
        end
        else if (Arg = '--timings') and (I <= ParamCount) then
        begin
          TimingsFile := ParamStr(I);
          Inc(I);
        end
        else if (Arg = '--from-json') and (I <= ParamCount) then
        begin
          FromJson := ParamStr(I);
          Inc(I);
        end
        else if (Arg = '--align-labels') and (I <= ParamCount) then
        begin
          AlignLabels := ParamStr(I);
          Inc(I);
        end
        else if (Arg = '--labels') and (I <= ParamCount) then
        begin
          LabelsFile := ParamStr(I);
          WantWords := True;
          Inc(I);
        end
        else if Arg = '--clip' then
          ClipMode := True
        else if Arg = '--listen' then
          Listen := True
        else if Arg = '--mics' then
          ListMicsOnly := True
        else if (Arg = '--mic') and (I <= ParamCount) then
        begin
          MicName := ParamStr(I);
          Inc(I);
        end
        else if (Arg = '--follow') and (I <= ParamCount) then
        begin
          FollowFile := ParamStr(I);
          Inc(I);
        end
        else if (Arg = '--part') and (I <= ParamCount) then
        begin
          Handler.Part := ParamStr(I);
          Inc(I);
        end
        else if (Arg = '--from') and (I <= ParamCount) then
        begin
          FollowFrom := StrToInt(ParamStr(I));
          Inc(I);
        end
        else if (Arg = '--check-line') and (I <= ParamCount) then
        begin
          CheckLine := ParamStr(I);
          ClipMode := True;
          Inc(I);
        end
        else if (Arg = '--heard') and (I <= ParamCount) then
        begin
          HeardText := ParamStr(I);
          HeardGiven := True;
          Inc(I);
        end
        else if (Arg = '--json') and (I <= ParamCount) then
        begin
          JsonFile := ParamStr(I);
          WantWords := True;
          Inc(I);
        end
        else if (Length(Arg) > 1) and (Arg[1] = '-') then
        begin
          WriteLn(ErrOutput, 'Unknown option ', Arg, ' (run without arguments for the usage)');
          Exit;
        end
        else if ModelFile = '' then
          ModelFile := Arg
        else if AudioFile = '' then
          AudioFile := Arg
        else
          Lang := Arg;
      end;
      if ListMicsOnly then
      begin
        // the microphones: no model, no whisper.cpp
        CapLib := LoadCapture('');
        ListMics(CapLib);
        ExitCode := 0;
        Exit;
      end;
      if Listen then
      begin
        // <model.bin> [language] --listen: no audio file
        if (AudioFile <> '') and SameText(Lang, WHISPER_LANGUAGE_AUTO) then
          Lang := AudioFile;
        AudioFile := '';
        // --check-line here grades each utterance; it is not a clip
        ClipMode := False;
        Handler.ListenLine := CheckLine;
        Handler.ListenWords := WantWords;
        if FollowFile <> '' then
        begin
          // the script, before the model: a wrong file fails at once
          Script := TWhisperScript.Create;
          Script.LoadFromText(WhisperLoadTextFile(FollowFile));
          if Length(Script.Lines) = 0 then
            raise EWhisperError.Create('No speeches in ' + FollowFile);
          WriteLn(Format('Script %s: %d speeches, %d words; speakers: %s', [FollowFile, Length(Script.Lines),
            Script.WordCount, string.Join(', ', Script.Speakers)]));
          for I := 0 to High(Script.Lines) do
            if (I = 0) or (Script.Lines[I].Section <> Script.Lines[I - 1].Section) then
              WriteLn(Format('  from %d: %s', [I, Script.Lines[I].Section]));
          if Handler.Part <> '' then
          begin
            PartFound := False;
            for I := 0 to High(Script.Lines) do
              if Script.IsPart(I, Handler.Part) then
                PartFound := True;
            if not PartFound then
              raise EWhisperError.CreateFmt('No speeches of %s in %s', [Handler.Part, FollowFile]);
          end;
          Handler.Follower := TWhisperScriptFollower.Create(Script);
          Handler.Follower.MoveTo(FollowFrom);
        end;
      end
      else if FollowFile <> '' then
        raise EWhisperError.Create('--follow goes with --listen');
      if HeardGiven then
      begin
        // a line against a given text: no model, no whisper.cpp
        if CheckLine = '' then
          raise EWhisperError.Create('--heard goes with --check-line');
        PrintLineCheck(CheckLine, HeardText);
        ExitCode := 0;
        Exit;
      end;
      if FromJson <> '' then
      begin
        // a saved transcription: no model, no whisper.cpp
        R := WhisperTranscriptionFromJson(WhisperLoadTextFile(FromJson), JsonParts);
        WriteLn(Format('%s: %d segment(s), %d word(s) (%s), %.2f s of audio, %d part(s)', [FromJson,
          Length(R.Segments), Length(R.Words), WhisperWordTimingName(R.WordTiming), R.AudioSeconds,
          Length(JsonParts)]));
        if LabelsFile <> '' then
        begin
          if Length(JsonParts) > 1 then
            WriteFileLabels(LabelsFile, JsonParts, R.Words)
          else
          begin
            WhisperSaveTextFile(LabelsFile, WhisperWordsToLabels(R.Words));
            WriteLn('Audacity labels written to ', LabelsFile);
          end;
        end;
        if AlignFile <> '' then
          // a JSON of one file does not name it: not the JSON as audio (an
          // --overlay without --audio copied the JSON into the book as audio)
          ReportAlignment(AlignFile, AlignIsWords, AlignLabels, TimingsFile, R, JsonParts, '');
        ExitCode := 0;
        Exit;
      end;
      if not CheckOnly and ((ModelFile = '') or ((AudioFile = '') and not Listen)) then
      begin
        WriteLn('Usage: WhisperConsole <model.bin> <audio> [language] [--translate] [--device NAME] [--tokens]');
        WriteLn('                      [--words] [--labels FILE] [--json FILE] [--no-dtw] [--no-flash] [--no-context]');
        WriteLn('                      [--prompt TEXT] [--carry-prompt] [--align BOOK.txt] [--align-labels FILE]');
        WriteLn('                      [--chapters] [--ffmpeg FOLDER] [--no-fill-gaps]');
        WriteLn('                      [--align-words WORDS.txt] [--timings FILE]');
        WriteLn('       WhisperConsole --from-json FILE [--align BOOK.txt | --align-words WORDS.txt]');
        WriteLn('                      [--align-labels FILE] [--timings FILE] [--labels FILE]');
        WriteLn('       WhisperConsole <model.bin> <clip> [language] --clip | --check-line TEXT [--prompt TEXT] [--words]');
        WriteLn('       WhisperConsole --check-line TEXT --heard TEXT');
        WriteLn('       WhisperConsole <model.bin> [language] --listen [--mic NAME|N] [--check-line TEXT] [--prompt TEXT]');
        WriteLn('       WhisperConsole --mics');
        WriteLn('       WhisperConsole --check');
        WriteLn('       WhisperConsole --bench <model.bin> <audio.wav> [language] [--seconds N|all] [--devices A,B]');
        WriteLn('                      [--runs N] [--threads N] [--also <model2.bin>]...');
        Exit;
      end;

      Lib := TWhisperLib.Load;
      for I := 0 to Lib.LoadLog.Count - 1 do
        WriteLn(Lib.LoadLog[I]);
      WriteLn(Format('whisper.cpp %s (binding checked against %s)', [Lib.Version, WHISPER_BINDING_VERSION]));
      WriteLn('System info: ', Lib.SystemInfo);
      WriteLn(Format('Languages: %d (%s ... %s)', [Lib.LanguageCount, Lib.LanguageCode(0),
        Lib.LanguageCode(Lib.LanguageCount - 1)]));
      Report := TStringList.Create;
      try
        LayoutOk := Lib.CheckLayout(Report);
        for I := 0 to Report.Count - 1 do
          WriteLn(Report[I]);
      finally
        Report.Free;
      end;
      Devs := Lib.SelectableDevices;
      WriteLn(Format('Selectable devices: %d', [Length(Devs)]));
      for I := 0 to High(Devs) do
        WriteLn(Format('  %s  (whisper gpu_device %d)', [WhisperDeviceText(Devs[I]), Devs[I].GpuIndex]));
      if not LayoutOk then
        Exit;
      if not CheckOnly and not Listen then
      begin
        // a file, a folder of files or a playlist
        AudioFiles := WhisperListAudioFiles(AudioFile);
        NeedFF := ByChapter or (FFmpegFolder <> '');
        for I := 0 to AudioFiles.Count - 1 do
          if not IsWav(AudioFiles[I]) then
            NeedFF := True;
        if NeedFF or (AudioFiles.Count > 1) then
        begin
          if NeedFF then
          begin
            FF := OpenFFmpeg(FFmpegFolder, Lib.LibraryFolder);
            WriteLn(FF.Description);
            if FF.Warning <> '' then
              WriteLn('WARNING: ', FF.Warning);
          end;
          // one part per file, or per chapter of a file with --chapters
          AudioIn := TWhisperAudioSet.Create(FF, AudioFiles, ByChapter);
          WriteLn(Format('Audio %s: %d file(s), %d part(s), about %.2f s', [AudioFile, AudioFiles.Count,
            Length(AudioIn.Parts), AudioIn.Parts[High(AudioIn.Parts)].Offset +
            AudioIn.Parts[High(AudioIn.Parts)].Duration]));
          for I := 0 to High(AudioIn.Parts) do
            WriteLn(Format('  part %d  %s --> %s  %s  (%s)', [I + 1,
              WhisperTimeToStr(Round(AudioIn.Parts[I].Offset * 100)),
              WhisperTimeToStr(Round((AudioIn.Parts[I].Offset + AudioIn.Parts[I].Duration) * 100)),
              AudioIn.Parts[I].Title, ExtractFileName(AudioIn.Parts[I].FileName)]));
        end;
      end;
      if Bench then
      begin
        Lib.AddLogListener(Handler.Log);
        ReadStart := Now;
        if AudioIn <> nil then
        begin
          Samples := AudioIn.Read(0);
          WriteLn(Format('Audio %s, part 1: %d samples at %d Hz, decoded in %d ms', [AudioFile, Length(Samples),
            WHISPER_SAMPLE_RATE, MilliSecondsBetween(Now, ReadStart)]));
        end
        else
        begin
          Samples := WhisperLoadWav(AudioFiles[0], Info);
          WriteLn(Format('Audio %s: %d channel(s), %d Hz, %d bits -> %d samples at %d Hz, read in %d ms',
            [AudioFile, Info.Channels, Info.SampleRate, Info.BitsPerSample, Length(Samples), WHISPER_SAMPLE_RATE,
             MilliSecondsBetween(Now, ReadStart)]));
        end;
        Benchmark := TWhisperBenchmark.Create(ModelFile, Samples);
        Params := TWhisperParams.Create;
        try
          Params.Language := Lang;
          Benchmark.Params := Params;
          Benchmark.ModelFiles.AddStrings(ExtraModels);
          Benchmark.MaxSeconds := BenchSeconds;
          Benchmark.StartSeconds := BenchStart;
          Benchmark.CpuThreads := Threads;
          Benchmark.Runs := Runs;
          // --devices: only the named ones, in the order given
          Picked := nil;
          if DeviceList <> '' then
          begin
            Names := TStringList.Create;
            try
              Names.CommaText := DeviceList;
              for BenchDevices := 0 to Names.Count - 1 do
              begin
                SetLength(Picked, Length(Picked) + 1);
                if not Lib.FindDevice(Trim(Names[BenchDevices]), Picked[High(Picked)]) then
                begin
                  WriteLn(ErrOutput, 'Unknown device ', Names[BenchDevices], ' (see the device list above)');
                  Exit;
                end;
              end;
            finally
              Names.Free;
            end;
          end;
          WriteLn(Format('Audio %s: %.1f s; timing %s per model and device', [AudioFile,
            WhisperSamplesSeconds(Samples), IfThen(BenchSeconds <= 0, 'all of it',
            IfThen(BenchStart < 0, Format('%.0f s of speech (chosen: not within 30 s of either end)', [BenchSeconds]),
            Format('%.0f s from %.1f s', [BenchSeconds, BenchStart])))]));
          Benchmark.OnStart := Handler.BenchDevice;
          Benchmark.OnResult := Handler.BenchResult;
          BenchResults := Benchmark.Run(Picked);
          Best := TWhisperBenchmark.Best(BenchResults);
          for I := 0 to Benchmark.ModelFiles.Count - 1 do
            if TWhisperBenchmark.Best(BenchResults, Benchmark.ModelFiles[I]) >= 0 then
              WriteLn(Format('Fastest for %s: %s', [ExtractFileName(Benchmark.ModelFiles[I]),
                BenchResults[TWhisperBenchmark.Best(BenchResults, Benchmark.ModelFiles[I])].Device.Name]));
          if Best >= 0 then
          begin
            WriteLn(Format('Fastest overall: %s on %s (%.2fx real time) - use --device %s',
              [ExtractFileName(BenchResults[Best].ModelFile), BenchResults[Best].Device.Name,
               BenchResults[Best].Speed, BenchResults[Best].Device.Name]));
            ExitCode := 0;
          end
          else
            WriteLn('No device succeeded');
        finally
          Params.Free;
          Benchmark.Free;
        end;
        Exit;
      end;
      if CheckOnly then
      begin
        ExitCode := 0;
        Exit;
      end;
      Lib.AddLogListener(Handler.Log);

      CP := Lib.DefaultContextParams;
      if not Lib.ContextParamsFor(DeviceName, CP) then
      begin
        WriteLn(ErrOutput, 'Unknown device ', DeviceName, ' (see the device list above)');
        Exit;
      end;
      if NoFlash then
        CP.flash_attn := False;
      if WantWords and not NoDtw and not WhisperEnableDtw(ModelFile, CP) then
        WriteLn(ErrOutput, 'Cannot read the model header for the DTW alignment heads: ',
          'word times come from token time stamps');
      Model := TWhisperModel.Create(ModelFile, CP);
      try
        WriteLn(Format('Model %s on %s: %s', [ModelFile, IfThen(DeviceName = '', 'the default device',
          DeviceName), Model.Description]));
        if Listen then
        begin
          // live: the capture library beside whisper.dll, or next to the program
          CapLib := LoadCapture(Lib.LibraryFolder);
          RunListen(Model, CapLib, Handler, MicName, Lang, Prompt, WantWords);
          ExitCode := 0;
          Exit;
        end;
        Samples := nil;
        if AudioIn = nil then
        begin
          // one WAV file: read directly
          ReadStart := Now;
          Samples := WhisperLoadWav(AudioFiles[0], Info);
          WriteLn(Format('Audio %s: %d channel(s), %d Hz, %d bits, %d frames -> %d samples (%.2f s), read in %d ms',
            [AudioFiles[0], Info.Channels, Info.SampleRate, Info.BitsPerSample, Info.Frames,
             Length(Samples), WhisperSamplesSeconds(Samples), MilliSecondsBetween(Now, ReadStart)]));
        end;
        if ClipMode then
        begin
          // one short clip: a line, an answer
          if AudioIn <> nil then
          begin
            if Length(AudioIn.Parts) <> 1 then
              raise EWhisperError.CreateFmt('--clip and --check-line take one file of at most %d s',
                [WHISPER_CLIP_MAX_SECONDS]);
            Samples := AudioIn.Read(0);
          end;
          RunClip(Model, Samples, Lang, Prompt, WantWords, CheckLine);
          ExitCode := 0;
          Exit;
        end;
        Params := TWhisperParams.Create;
        Run := TWhisperRun.Create(Model, Params);
        try
          Params.Language := Lang;
          Params.Translate := Translate;
          if Threads > 0 then
            Params.Threads := Threads;
          Params.TokenTimestamps := Tokens;
          Params.NoContext := NoContext;
          Params.InitialPrompt := Prompt;
          Params.CarryInitialPrompt := CarryPrompt;
          if NoContext then
            Params.MaxTextContext := 0;   // no_context alone only drops an earlier run's text
          Run.IncludeTokens := Tokens;
          Run.IncludeWords := WantWords;
          Handler.ShowTokens := Tokens;
          Run.OnSegment := Handler.Segment;
          Run.OnProgress := Handler.Progress;
          WriteLn(Format('Transcribing: language %s, %d threads, %s, flash attention %s, ' +
            'previous text as context %s', [Params.Language, Params.Threads,
            IfThen(Translate, 'translate to English', 'transcribe'), BoolToStr(CP.flash_attn, True),
            BoolToStr(Params.MaxTextContext > 0, True) +
            IfThen((Params.MaxTextContext = 0) and CarryPrompt and (Prompt <> ''), ', initial prompt in every window', '')]));
          if AudioIn <> nil then
          begin
            // part by part, on the joined time line
            R := Default(TWhisperTranscription);
            for I := 0 to High(AudioIn.Parts) do
            begin
              PartTitle := AudioIn.Parts[I].Title;
              ReadStart := Now;
              Samples := AudioIn.Read(I);
              WriteLn(Format('Part %d of %d "%s" (%s at %s): %.2f s decoded in %d ms', [I + 1,
                Length(AudioIn.Parts), PartTitle, ExtractFileName(AudioIn.Parts[I].FileName),
                WhisperTimeToStr(Round(AudioIn.Parts[I].Offset * 100)), WhisperSamplesSeconds(Samples),
                MilliSecondsBetween(Now, ReadStart)]));
              if Length(Samples) = 0 then
                Continue;
              Handler.Offset := Round(AudioIn.Parts[I].Offset * 100);
              Part := Run.Execute(Samples);
              if FillGaps and (Part.ResultCode = 0) and not Part.Cancelled then
                FillAndReport(Run, Samples, Part, AudioIn.Parts[I].Offset, Prompt);
              // the pause before a word is not the word (DTW starts it early)
              if WantWords then
                WriteLn(Format('Word edges trimmed of silence: %d', [WhisperTrimWordSilence(Part, Samples)]));
              WhisperAppendTranscription(R, Part, AudioIn.Parts[I].Offset);
              // Keep the language the first chapter was heard in.
              if SameText(Params.Language, WHISPER_LANGUAGE_AUTO) and (Part.LanguageCode <> '') then
                Params.Language := Part.LanguageCode;
              if (Part.ResultCode <> 0) or Part.Cancelled then
                Break;
            end;
            Handler.Offset := 0;
          end
          else
          begin
            R := Run.Execute(Samples);
            if FillGaps and (R.ResultCode = 0) and not R.Cancelled then
              FillAndReport(Run, Samples, R, 0, Prompt);
            if WantWords then
              WriteLn(Format('Word edges trimmed of silence: %d', [WhisperTrimWordSilence(R, Samples)]));
          end;
          WriteLn(Format('Result %d (%s): %d segment(s), language %s (%s), %.2f s of audio in %d ms',
            [R.ResultCode, WhisperResultText(R.ResultCode), Length(R.Segments), R.LanguageCode,
             R.LanguageName, R.AudioSeconds, R.ElapsedMs]));
          if WantWords then
          begin
            WriteLn(Format('%d word(s), timing: %s', [Length(R.Words), WhisperWordTimingName(R.WordTiming)]));
            if (LabelsFile = '') and (JsonFile = '') and (AlignFile = '') then
              for I := 0 to High(R.Words) do
                WriteLn(Format('  [%s --> %s] p=%.3f  %s', [WhisperTimeToStr(R.Words[I].T0),
                  WhisperTimeToStr(R.Words[I].T1), R.Words[I].Probability, R.Words[I].Text]));
            if LabelsFile <> '' then
            begin
              if (AudioIn <> nil) and (AudioIn.Files.Count > 1) then
                WriteFileLabels(LabelsFile, AudioIn.Parts, R.Words)
              else
              begin
                // one file: its own time line (a chapter's start included)
                WhisperSaveTextFile(LabelsFile, WhisperWordsToLabels(R.Words));
                WriteLn('Audacity labels written to ', LabelsFile);
              end;
            end;
            if JsonFile <> '' then
            begin
              if AudioIn <> nil then
                WhisperSaveTextFile(JsonFile, WhisperTranscriptionToJson(R, AudioIn.Parts))
              else
                WhisperSaveTextFile(JsonFile, WhisperWordsToJson(R));
              WriteLn('JSON written to ', JsonFile);
            end;
            if AlignFile <> '' then
              if AudioIn <> nil then
                ReportAlignment(AlignFile, AlignIsWords, AlignLabels, TimingsFile, R, AudioIn.Parts, AudioFile)
              else
                ReportAlignment(AlignFile, AlignIsWords, AlignLabels, TimingsFile, R, nil, AudioFile);
          end;
          Lib.RemoveLogListener(Handler.Log);   // timings go to stderr
          if Assigned(Lib.Flat.whisper_print_timings) then
            Lib.Flat.whisper_print_timings(Model.Handle);
          if R.ResultCode = 0 then
            ExitCode := 0;
        finally
          Run.Free;
          Params.Free;
        end;
      finally
        Model.Free;
      end;
    except
      on E: Exception do
        WriteLn(ErrOutput, E.ClassName, ': ', E.Message);
    end;
  finally
    Handler.Follower.Free;
    Script.Free;
    CapLib.Free;
    AudioIn.Free;
    AudioFiles.Free;
    FF.Free;
    ExtraModels.Free;
    if TWhisperLib.IsLoaded then
      TWhisperLib.Instance.RemoveLogListener(Handler.Log);
    Handler.Free;
  end;
end.
