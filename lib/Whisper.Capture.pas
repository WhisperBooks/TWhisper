{ @abstract(Live speech from a microphone: capture, utterances found by the
  pauses between them, each transcribed as a short clip (TWhisper-37).)

  Three layers, each usable alone:
  @unorderedList(
    @item(@link(TWhisperCaptureLib) and @link(TWhisperCapture): the
      microphone, through the whispercapture library (native/whispercapture:
      a small C wrapper with miniaudio compiled in - public domain or MIT No
      Attribution - built by the owner like the whisper.cpp libraries;
      whispercapture.dll, libwhispercapture.so, libwhispercapture.dylib).
      Loaded DYNAMICALLY, like whisper.cpp. Only the wrapper's flat
      functions are bound (ints, floats, pointers): miniaudio keeps no ABI
      between versions, so a newer one is a rebuild of the library, never a
      change here. Audio arrives as mono float at 16 kHz, converted by
      miniaudio from whatever the device gives.)
    @item(@link(TWhisperUtteranceDetector): framework-free, no library -
      cuts a stream of samples into utterances at the pauses: 20 ms frames,
      a frame is speech when its RMS level is over both
      @link(TWhisperUtteranceDetector.MinLevel) and
      @link(TWhisperUtteranceDetector.SpeechFactor) times the room's noise
      floor - the quietest frame of the last 3 s, which the gaps between
      words reach, so a steady fan or hum is learned even while someone
      speaks. An utterance starts at the
      first of three speech frames in five, with
      @link(TWhisperUtteranceDetector.PreRollMs) before it (a first
      consonant is quiet), and ends after
      @link(TWhisperUtteranceDetector.EndSilenceMs) without speech, with
      @link(TWhisperUtteranceDetector.TailMs) after its last speech frame.
      One with less speech than @link(TWhisperUtteranceDetector.MinSpeechMs)
      is dropped (a click, a cough), and so is one as steady as a machine:
      speech frames whose levels vary by less than
      @link(TWhisperUtteranceDetector.MinVariation) (a fan switched on
      counts as speech until the noise floor has learned it, 3 s); one that reaches
      @link(TWhisperUtteranceDetector.MaxSeconds) is cut there and goes on
      as the next (Continued).)
    @item(@link(TWhisperListener): a thread that reads the microphone,
      feeds the detector and transcribes each utterance with
      WhisperTranscribeClip (Whisper.Core): greedy, one window, the same
      text for the same audio. Its events come on ITS thread: a GUI
      synchronizes. The microphone keeps recording into its buffer while an
      utterance is transcribed, so nothing is lost to a slow model.)
  )

  To check a spoken line, pass the utterance's text to WhisperCheckLine
  (Whisper.Align). Never give the line as the prompt: given the line, the
  model leans towards hearing it said right.

  Compiles with Delphi and FPC. The microphone needs the platform's
  permission (macOS: NSMicrophoneUsageDescription in the app's Info.plist;
  Android: RECORD_AUDIO; iOS is not supported by TWhisper). }
unit Whisper.Capture;

{$I Whisper.inc}

interface

uses
  SysUtils, Classes,
  Whisper.Types, Whisper.DynLib, Whisper.Core;

const
  { The whispercapture API this unit binds (WCAP_API_VERSION in
    native/whispercapture/whisper_capture.h). }
  WHISPER_CAPTURE_API_VERSION = 1;
  { Samples per frame of the utterance detector (20 ms at 16 kHz). }
  WHISPER_DETECT_FRAME = WHISPER_SAMPLE_RATE div 50;

type
  { A capture device (microphone) as the audio system lists it. }
  TWhisperCaptureDevice = record
    { Its place in the list (for @link(TWhisperCapture.Create)). }
    Index: Integer;
    { Its name (UTF-8 from the system). }
    Name: string;
    { The system's default capture device. }
    IsDefault: Boolean;
  end;
  { Capture devices, in the system's order. }
  TWhisperCaptureDeviceArray = array of TWhisperCaptureDevice;

  { Opaque handle of an open device (wcap_capture). }
  PWcapCapture = Pointer;

  { The whispercapture library: loaded once with @link(Load), unloaded by
    Free (no TWhisperCapture may be open then). }
  TWhisperCaptureLib = class
  private
    { The loaded library. }
    FLib: TWhisperDynLib;
    { wcap_api_version. }
    FApiVersion: function: Int32; cdecl;
    { wcap_miniaudio_version. }
    FMiniaudioVersion: function: PAnsiChar; cdecl;
    { wcap_result_text. }
    FResultText: function(AResult: Int32): PAnsiChar; cdecl;
    { wcap_devices. }
    FDevices: function: Int32; cdecl;
    { wcap_device_name. }
    FDeviceName: function(AIndex: Int32; ABuffer: PAnsiChar; ASize: Int32): Int32; cdecl;
    { wcap_device_is_default. }
    FDeviceIsDefault: function(AIndex: Int32): Int32; cdecl;
    { wcap_backend_name. }
    FBackendName: function: PAnsiChar; cdecl;
    { wcap_open. }
    FOpen: function(AIndex, ASampleRate, ABufferSeconds: Int32; AResult: PInteger): PWcapCapture; cdecl;
    { wcap_start. }
    FStart: function(ACapture: PWcapCapture): Int32; cdecl;
    { wcap_stop. }
    FStop: function(ACapture: PWcapCapture): Int32; cdecl;
    { wcap_available. }
    FAvailable: function(ACapture: PWcapCapture): Int32; cdecl;
    { wcap_read. }
    FRead: function(ACapture: PWcapCapture; ADest: PSingle; AMax: Int32): Int32; cdecl;
    { wcap_dropped. }
    FDropped: function(ACapture: PWcapCapture): Int64; cdecl;
    { wcap_device_rate. }
    FDeviceRate: function(ACapture: PWcapCapture): Int32; cdecl;
    { wcap_close. }
    FClose: procedure(ACapture: PWcapCapture); cdecl;
    { Binds every export. @raises(EWhisperError when one is missing.) }
    procedure BindAll;
  public
    { Use @link(Load). }
    constructor Create(ALib: TWhisperDynLib);
    { Unloads the library. }
    destructor Destroy; override;
    { File names tried for the library on this platform (no folder). }
    class function LibraryNames: TStringList; static;
    { Loads the library.
      @param(AFolder  '' = next to the program, then the system's search
        path; a folder = there first (e.g. TWhisperLib.LibraryFolder,
        beside whisper.dll).)
      @returns(The library; the caller frees it.)
      @raises(EWhisperError when it cannot be loaded, an export is missing
        or its API version is not WHISPER_CAPTURE_API_VERSION.) }
    class function Load(const AFolder: string = ''): TWhisperCaptureLib; static;
    { Text of a whispercapture result (a negative miniaudio result). }
    function ResultText(AResult: Integer): string;
    { The capture devices, listed again. @raises(EWhisperError when the
      audio system cannot list them.) }
    function Devices: TWhisperCaptureDeviceArray;
    { The device whose name is ANameOrIndex, or whose index it is (a
      number); a name may be part of the device's name (case ignored).
      @returns(Its index, or -2 when none matches; '' = -1, the default.) }
    function FindDevice(const ANameOrIndex: string): Integer;
    { miniaudio's version ('0.11.26'). }
    function MiniaudioVersion: string;
    { The audio system in use (WASAPI, Core Audio, PulseAudio, ALSA,
      AAudio ...) once devices were listed or one was opened. }
    function BackendName: string;
    { The file the library was loaded from. }
    function FileName: string;
  end;

  { An open microphone: mono float at WHISPER_SAMPLE_RATE into a buffer of
    BufferSeconds, read with @link(Read) on one thread. }
  TWhisperCapture = class
  private
    { The library (not owned). }
    FLib: TWhisperCaptureLib;
    { wcap_capture. }
    FHandle: PWcapCapture;
    { Backing field of @link(Active). }
    FActive: Boolean;
  public
    { Opens a device (not started).
      @param(ALib  The library; it must outlive this object.)
      @param(ADeviceIndex  From @link(TWhisperCaptureLib.Devices); -1 =
        the system's default.)
      @param(ABufferSeconds  Audio kept while not read; beyond it the
        oldest new samples are dropped (@link(Dropped)).)
      @raises(EWhisperError when the device cannot be opened.) }
    constructor Create(ALib: TWhisperCaptureLib; ADeviceIndex: Integer = -1; ABufferSeconds: Integer = 60);
    { Stops and closes the device. }
    destructor Destroy; override;
    { Starts recording. @raises(EWhisperError on failure.) }
    procedure Start;
    { Stops recording; what was recorded stays readable. }
    procedure Stop;
    { Samples waiting. }
    function Available: Integer;
    { Reads up to ACount waiting samples into ABuffer[0..]; returns how
      many. ABuffer must hold ACount samples. }
    function Read(var ABuffer: TWhisperSamples; ACount: Integer): Integer;
    { Samples lost because they were not read in time, since opening. }
    function Dropped: Int64;
    { The rate the device itself records at (before conversion to 16 kHz). }
    function DeviceRate: Integer;
    { Recording. }
    property Active: Boolean read FActive;
  end;

  { An utterance the detector found. }
  TWhisperUtterance = record
    { Its samples, 16 kHz mono (with the pre-roll and the tail). }
    Samples: TWhisperSamples;
    { Where it starts, seconds since the detector began (its pre-roll
      included). }
    StartSeconds: Double;
    { Seconds of speech frames in it. }
    SpeechSeconds: Double;
    { It goes on from the one before, cut at MaxSeconds. }
    Continued: Boolean;
    { It was cut at MaxSeconds and goes on in the next. }
    CutOff: Boolean;
  end;

  { Why the detector dropped an utterance (TWhisper-38). }
  TWhisperDropReason = (
    { Less speech than MinSpeechMs: a click, a rustle, a cough. }
    wdrTooShort,
    { Steadier than MinVariation: a machine (a fan switched on). }
    wdrSteady);

  { An utterance the detector dropped, for a log (TWhisper-38). }
  TWhisperDroppedUtterance = record
    { Where it started, seconds since the detector began. }
    StartSeconds: Double;
    { Its length, seconds. }
    Seconds: Double;
    { Seconds of speech frames in it. }
    SpeechSeconds: Double;
    { How much its speech levels varied (standard deviation over mean). }
    Variation: Double;
    { Why it was dropped. }
    Reason: TWhisperDropReason;
  end;

  { Cuts a stream of 16 kHz samples into utterances at the pauses (see the
    unit description). Framework-free, no library, one thread. }
  TWhisperUtteranceDetector = class
  private
    { Samples not yet a whole frame. }
    FPart: TWhisperSamples;
    { Samples in FPart. }
    FPartCount: Integer;
    { Recent samples kept for the pre-roll, while nobody speaks (a ring). }
    FPre: TWhisperSamples;
    { Next write position in FPre. }
    FPrePos: Integer;
    { Samples in FPre (up to its length). }
    FPreCount: Integer;
    { The utterance being collected. }
    FCur: TWhisperSamples;
    { Samples in FCur. }
    FCurCount: Integer;
    { Samples of FCur up to the end of its last speech frame. }
    FCurSpeechEnd: Integer;
    { Speech frames in FCur. }
    FCurSpeechFrames: Integer;
    { Sum of the speech frames' levels in FCur. }
    FCurLevelSum: Double;
    { Sum of their squares. }
    FCurLevelSquares: Double;
    { Speech frames in FCurLevelSum (those after the start test). }
    FCurLevelFrames: Integer;
    { Frames without speech since the last speech frame. }
    FQuiet: Integer;
    { An utterance is being collected. }
    FInSpeech: Boolean;
    { The next utterance continues a cut one. }
    FContinue: Boolean;
    { Speech flags of the last five frames (bits). }
    FRecent: Integer;
    { Frames seen since the start. }
    FFrames: Int64;
    { Sample (since the start) where FCur begins. }
    FCurStart: Int64;
    { The noise floor: the lowest of FLevels. }
    FNoise: Double;
    { RMS levels of the last frames (a ring of NOISE_FRAMES). }
    FLevels: array of Double;
    { Next write position in FLevels. }
    FLevelPos: Integer;
    { Levels in FLevels (up to its length). }
    FLevelCount: Integer;
    { Finished utterances not yet taken. }
    FReady: array of TWhisperUtterance;
    { Backing field of @link(MinLevel). }
    FMinLevel: Double;
    { Backing field of @link(SpeechFactor). }
    FSpeechFactor: Double;
    { Backing field of @link(PreRollMs). }
    FPreRollMs: Integer;
    { Backing field of @link(TailMs). }
    FTailMs: Integer;
    { Backing field of @link(EndSilenceMs). }
    FEndSilenceMs: Integer;
    { Backing field of @link(MinSpeechMs). }
    FMinSpeechMs: Integer;
    { Backing field of @link(MaxSeconds). }
    FMaxSeconds: Double;
    { Backing field of @link(LastLevel). }
    FLastLevel: Double;
    { Backing field of @link(MinVariation). }
    FMinVariation: Double;
    { Dropped utterances not yet taken (@link(NextDropped)). }
    FDroppedList: array of TWhisperDroppedUtterance;
    { One frame: decides speech, collects, ends utterances. }
    procedure Frame(const AFrame: PSingle);
    { Appends ACount samples to FCur. }
    procedure AddToCurrent(const ASamples: PSingle; ACount: Integer);
    { Keeps a frame in the pre-roll ring. }
    procedure AddToPreRoll(const ASamples: PSingle; ACount: Integer);
    { Ends the current utterance at ALength samples (kept or dropped). }
    procedure Finish(ALength: Integer; ACutOff: Boolean);
  public
    { A detector with the default settings. }
    constructor Create;
    { Back to the start: nothing collected, the noise floor forgotten. }
    procedure Reset;
    { Takes ACount samples (16 kHz mono) in. }
    procedure Feed(const ASamples: TWhisperSamples; ACount: Integer);
    { Ends an utterance in progress now (at the end of listening): kept
      when it has enough speech. }
    procedure Flush;
    { Takes the next finished utterance. @returns(@false when none.) }
    function Next(out AUtterance: TWhisperUtterance): Boolean;
    { An utterance is being collected now. }
    function Speaking: Boolean;
    { Takes the next dropped utterance (TWhisper-38). @returns(@false when
      none.) }
    function NextDropped(out ADropped: TWhisperDroppedUtterance): Boolean;
    { Lowest RMS level that can be speech (default 0.01, as
      WhisperTranscribeClip's sound test). }
    property MinLevel: Double read FMinLevel write FMinLevel;
    { Speech is this many times louder than the noise floor (default 4). }
    property SpeechFactor: Double read FSpeechFactor write FSpeechFactor;
    { Audio kept before an utterance's first speech frame, ms (300). }
    property PreRollMs: Integer read FPreRollMs write FPreRollMs;
    { Audio kept after its last speech frame, ms (200). }
    property TailMs: Integer read FTailMs write FTailMs;
    { Silence that ends an utterance, ms (700). }
    property EndSilenceMs: Integer read FEndSilenceMs write FEndSilenceMs;
    { Least speech for an utterance to be kept, ms (150). }
    property MinSpeechMs: Integer read FMinSpeechMs write FMinSpeechMs;
    { Longest utterance, seconds (29): one longer is cut and goes on. }
    property MaxSeconds: Double read FMaxSeconds write FMaxSeconds;
    { Least variation of an utterance's speech levels (their standard
      deviation over their mean; 0.15): steadier is a machine, dropped.
      Speech varies by 0.3 and more (syllables), a fan by about 0.05. 0 =
      keep everything. }
    property MinVariation: Double read FMinVariation write FMinVariation;
    { The RMS level of the last frame (for a level meter). }
    property LastLevel: Double read FLastLevel;
    { The noise floor now. }
    property NoiseLevel: Double read FNoise;
  end;

  { What @link(TWhisperListener) heard: the utterance and its text. }
  TWhisperHeard = record
    { The utterance (its samples, where it starts). }
    Utterance: TWhisperUtterance;
    { WhisperTranscribeClip's result: Text, Silent, Transcription. }
    Clip: TWhisperClip;
  end;

  { Fired with each utterance transcribed (on the listener's thread). }
  TWhisperHeardEvent = procedure(Sender: TObject; const AHeard: TWhisperHeard) of object;
  { Fired when speech starts (on the listener's thread). }
  TWhisperSpeechEvent = procedure(Sender: TObject; AStartSeconds: Double) of object;
  { Fired when listening fails (on the listener's thread); it stops. }
  TWhisperListenErrorEvent = procedure(Sender: TObject; const AMessage: string) of object;
  { Fired with an utterance the detector dropped (on the listener's
    thread; TWhisper-38). }
  TWhisperDroppedEvent = procedure(Sender: TObject; const ADropped: TWhisperDroppedUtterance) of object;
  { Fired once after QuietSeconds without speech (on the listener's
    thread; TWhisper-38): a reader who has dried, a prompt due. }
  TWhisperQuietEvent = procedure(Sender: TObject; AQuietSeconds: Double) of object;

  { Listens to a microphone and transcribes each utterance (see the unit
    description). Set the properties, @link(Start), @link(Stop). }
  TWhisperListener = class
  private
    { The model (not owned). }
    FModel: TWhisperModel;
    { The capture library (not owned). }
    FLib: TWhisperCaptureLib;
    { The detector (owned). }
    FDetector: TWhisperUtteranceDetector;
    { The worker thread while listening. }
    FThread: TThread;
    { Backing field of @link(DeviceIndex). }
    FDeviceIndex: Integer;
    { Backing field of @link(Language). }
    FLanguage: string;
    { Backing field of @link(Prompt). }
    FPrompt: string;
    { Backing field of @link(Words). }
    FWords: Boolean;
    { Backing field of @link(OnHeard). }
    FOnHeard: TWhisperHeardEvent;
    { Backing field of @link(OnSpeechStart). }
    FOnSpeechStart: TWhisperSpeechEvent;
    { Backing field of @link(OnError). }
    FOnError: TWhisperListenErrorEvent;
    { Backing field of @link(Dropped). }
    FDropped: Int64;
    { Backing field of @link(DeviceRate). }
    FDeviceRate: Integer;
    { Backing field of @link(OnDropped). }
    FOnDropped: TWhisperDroppedEvent;
    { Backing field of @link(OnQuiet). }
    FOnQuiet: TWhisperQuietEvent;
    { Backing field of @link(QuietSeconds). }
    FQuietSeconds: Double;
  public
    { A listener on AModel through ALib; both must outlive it. }
    constructor Create(AModel: TWhisperModel; ALib: TWhisperCaptureLib);
    { Stops listening. }
    destructor Destroy; override;
    { Opens the device and starts listening (returns at once).
      @raises(EWhisperError when the device cannot be opened or started.) }
    procedure Start;
    { Stops listening: an utterance in progress is still transcribed and
      reported (on the listener's thread) before Stop returns. }
    procedure Stop;
    { Listening. }
    function Listening: Boolean;
    { The detector: its settings may be changed before @link(Start). }
    property Detector: TWhisperUtteranceDetector read FDetector;
    { Device to listen to (-1 = the system default). }
    property DeviceIndex: Integer read FDeviceIndex write FDeviceIndex;
    { Language of the speech ('en'; 'auto' or '' = detect each time). }
    property Language: string read FLanguage write FLanguage;
    { Words to expect (names) - never the line being checked. }
    property Prompt: string read FPrompt write FPrompt;
    { Time the words too. }
    property Words: Boolean read FWords write FWords;
    { Samples the microphone lost in the last listening (not read in
      time: a model far too slow). }
    property Dropped: Int64 read FDropped;
    { The rate the device recorded at in the last listening. }
    property DeviceRate: Integer read FDeviceRate;
    { Each utterance transcribed (listener's thread). }
    property OnHeard: TWhisperHeardEvent read FOnHeard write FOnHeard;
    { Speech started (listener's thread). }
    property OnSpeechStart: TWhisperSpeechEvent read FOnSpeechStart write FOnSpeechStart;
    { Listening failed and stopped (listener's thread). }
    property OnError: TWhisperListenErrorEvent read FOnError write FOnError;
    { An utterance was dropped - too short or too steady (listener's
      thread). }
    property OnDropped: TWhisperDroppedEvent read FOnDropped write FOnDropped;
    { No speech for QuietSeconds (listener's thread): fired once per
      stretch of quiet, counted from the end of the last utterance (or
      from Start). }
    property OnQuiet: TWhisperQuietEvent read FOnQuiet write FOnQuiet;
    { Seconds without speech before OnQuiet (3; 0 = never). }
    property QuietSeconds: Double read FQuietSeconds write FQuietSeconds;
  end;

implementation

type
  { The listener's worker. }
  TListenThread = class(TThread)
  private
    { The listener (not owned). }
    FOwner: TWhisperListener;
  protected
    { Reads, detects, transcribes until terminated. }
    procedure Execute; override;
  public
    { A suspended worker for AOwner. }
    constructor Create(AOwner: TWhisperListener);
  end;

{ TWhisperCaptureLib }

constructor TWhisperCaptureLib.Create(ALib: TWhisperDynLib);
begin
  inherited Create;
  FLib := ALib;
end;

destructor TWhisperCaptureLib.Destroy;
begin
  FApiVersion := nil;
  FMiniaudioVersion := nil;
  FResultText := nil;
  FDevices := nil;
  FDeviceName := nil;
  FDeviceIsDefault := nil;
  FBackendName := nil;
  FOpen := nil;
  FStart := nil;
  FStop := nil;
  FAvailable := nil;
  FRead := nil;
  FDropped := nil;
  FDeviceRate := nil;
  FClose := nil;
  FreeAndNil(FLib);
  inherited;
end;

class function TWhisperCaptureLib.LibraryNames: TStringList;
begin
  Result := TStringList.Create;
  {$if defined(MSWINDOWS)}
  Result.Add('whispercapture.dll');
  Result.Add('libwhispercapture.dll');      // MinGW builds
  {$elseif defined(WHISPER_MACOS)}
  Result.Add('libwhispercapture.dylib');
  {$else}
  Result.Add('libwhispercapture.so');
  {$endif}
end;

procedure TWhisperCaptureLib.BindAll;
begin
  FLib.SymbolErrorMode := semRaise;
  FLib.Bind(FApiVersion, 'wcap_api_version');
  FLib.Bind(FMiniaudioVersion, 'wcap_miniaudio_version');
  FLib.Bind(FResultText, 'wcap_result_text');
  FLib.Bind(FDevices, 'wcap_devices');
  FLib.Bind(FDeviceName, 'wcap_device_name');
  FLib.Bind(FDeviceIsDefault, 'wcap_device_is_default');
  FLib.Bind(FBackendName, 'wcap_backend_name');
  FLib.Bind(FOpen, 'wcap_open');
  FLib.Bind(FStart, 'wcap_start');
  FLib.Bind(FStop, 'wcap_stop');
  FLib.Bind(FAvailable, 'wcap_available');
  FLib.Bind(FRead, 'wcap_read');
  FLib.Bind(FDropped, 'wcap_dropped');
  FLib.Bind(FDeviceRate, 'wcap_device_rate');
  FLib.Bind(FClose, 'wcap_close');
end;

class function TWhisperCaptureLib.Load(const AFolder: string): TWhisperCaptureLib;
var
  Names, Tried: TStringList;
  Lib: TWhisperDynLib;
  I: Integer;
  Path: string;
begin
  Lib := nil;
  Names := LibraryNames;
  Tried := TStringList.Create;
  try
    if AFolder <> '' then
      for I := 0 to Names.Count - 1 do
      begin
        Path := IncludeTrailingPathDelimiter(AFolder) + Names[I];
        Tried.Add(Path);
        if FileExists(Path) then
        begin
          Lib := TWhisperDynLib.Load(Path, False);
          if Lib <> nil then
            Break;
        end;
      end;
    if Lib = nil then
      for I := 0 to Names.Count - 1 do
      begin
        Tried.Add(Names[I]);
        Lib := TWhisperDynLib.Load(Names[I], False);
        if Lib <> nil then
          Break;
      end;
    if Lib = nil then
      raise EWhisperError.Create('The capture library (native/whispercapture) cannot be loaded; tried: ' +
        StringReplace(Tried.Text, sLineBreak, '; ', [rfReplaceAll]));
  finally
    Tried.Free;
    Names.Free;
  end;
  Result := TWhisperCaptureLib.Create(Lib);
  try
    try
      Result.BindAll;
    except
      on E: EWhisperDynLibError do
        raise EWhisperError.CreateFmt('%s is not a whispercapture library this unit can use: %s',
          [Lib.FileName, E.Message]);
    end;
    if Result.FApiVersion() <> WHISPER_CAPTURE_API_VERSION then
      raise EWhisperError.CreateFmt('%s has whispercapture API %d; this unit needs %d - rebuild it from ' +
        'native/whispercapture', [Lib.FileName, Result.FApiVersion(), WHISPER_CAPTURE_API_VERSION]);
  except
    Result.Free;
    raise;
  end;
end;

function TWhisperCaptureLib.ResultText(AResult: Integer): string;
begin
  Result := Format('%s (%d)', [WhisperStr(FResultText(AResult)), AResult]);
end;

function TWhisperCaptureLib.Devices: TWhisperCaptureDeviceArray;
var
  N, I, L: Integer;
  Buf: UTF8String;
begin
  Result := nil;
  N := FDevices();
  if N < 0 then
    raise EWhisperError.Create('The capture devices cannot be listed: ' + ResultText(N));
  SetLength(Result, N);
  for I := 0 to N - 1 do
  begin
    Result[I].Index := I;
    L := FDeviceName(I, nil, 0);
    Buf := '';
    if L > 0 then
    begin
      SetLength(Buf, L + 1);
      FDeviceName(I, PAnsiChar(Buf), L + 1);
      SetLength(Buf, L);
    end;
    Result[I].Name := string(Buf);
    Result[I].IsDefault := FDeviceIsDefault(I) = 1;
  end;
end;

function TWhisperCaptureLib.FindDevice(const ANameOrIndex: string): Integer;
var
  Devs: TWhisperCaptureDeviceArray;
  I, N: Integer;
begin
  if Trim(ANameOrIndex) = '' then
    Exit(-1);
  Devs := Devices;
  if TryStrToInt(Trim(ANameOrIndex), N) then
  begin
    if (N >= -1) and (N < Length(Devs)) then
      Exit(N);
    Exit(-2);
  end;
  for I := 0 to High(Devs) do
    if SameText(Devs[I].Name, ANameOrIndex) then
      Exit(I);
  for I := 0 to High(Devs) do
    if Pos(LowerCase(ANameOrIndex), LowerCase(Devs[I].Name)) > 0 then
      Exit(I);
  Result := -2;
end;

function TWhisperCaptureLib.MiniaudioVersion: string;
begin
  Result := WhisperStr(FMiniaudioVersion());
end;

function TWhisperCaptureLib.BackendName: string;
begin
  Result := WhisperStr(FBackendName());
end;

function TWhisperCaptureLib.FileName: string;
begin
  Result := FLib.FileName;
end;

{ TWhisperCapture }

constructor TWhisperCapture.Create(ALib: TWhisperCaptureLib; ADeviceIndex: Integer; ABufferSeconds: Integer);
var
  R: Integer;
begin
  inherited Create;
  FLib := ALib;
  R := 0;
  FHandle := FLib.FOpen(ADeviceIndex, WHISPER_SAMPLE_RATE, ABufferSeconds, @R);
  if FHandle = nil then
    raise EWhisperError.CreateFmt('The capture device %d cannot be opened: %s', [ADeviceIndex,
      FLib.ResultText(R)]);
end;

destructor TWhisperCapture.Destroy;
begin
  if FHandle <> nil then
    FLib.FClose(FHandle);
  FHandle := nil;
  inherited;
end;

procedure TWhisperCapture.Start;
var
  R: Integer;
begin
  R := FLib.FStart(FHandle);
  if R <> 0 then
    raise EWhisperError.Create('The capture device cannot be started: ' + FLib.ResultText(R));
  FActive := True;
end;

procedure TWhisperCapture.Stop;
begin
  if FActive then
    FLib.FStop(FHandle);
  FActive := False;
end;

function TWhisperCapture.Available: Integer;
begin
  Result := FLib.FAvailable(FHandle);
end;

function TWhisperCapture.Read(var ABuffer: TWhisperSamples; ACount: Integer): Integer;
begin
  if ACount > Length(ABuffer) then
    ACount := Length(ABuffer);
  if ACount <= 0 then
    Exit(0);
  Result := FLib.FRead(FHandle, @ABuffer[0], ACount);
end;

function TWhisperCapture.Dropped: Int64;
begin
  Result := FLib.FDropped(FHandle);
end;

function TWhisperCapture.DeviceRate: Integer;
begin
  Result := FLib.FDeviceRate(FHandle);
end;

{ TWhisperUtteranceDetector }

const
  { Frames of the start test: three speech frames among the last five. }
  START_WINDOW = 5;
  { Speech frames among START_WINDOW that start an utterance. }
  START_FRAMES = 3;
  { Frames whose quietest is the noise floor (3 s). }
  NOISE_FRAMES = 150;

constructor TWhisperUtteranceDetector.Create;
begin
  inherited Create;
  FMinLevel := 0.01;
  FSpeechFactor := 4;
  FPreRollMs := 300;
  FTailMs := 200;
  FEndSilenceMs := 700;
  FMinSpeechMs := 150;
  FMaxSeconds := 29;
  FMinVariation := 0.15;
  Reset;
end;

procedure TWhisperUtteranceDetector.Reset;
begin
  SetLength(FPart, WHISPER_DETECT_FRAME);
  FPartCount := 0;
  FPre := nil;
  FPrePos := 0;
  FPreCount := 0;
  FCur := nil;
  FCurCount := 0;
  FCurSpeechEnd := 0;
  FCurSpeechFrames := 0;
  FCurLevelSum := 0;
  FCurLevelSquares := 0;
  FCurLevelFrames := 0;
  FQuiet := 0;
  FInSpeech := False;
  FContinue := False;
  FRecent := 0;
  FFrames := 0;
  FCurStart := 0;
  FNoise := 0;
  SetLength(FLevels, NOISE_FRAMES);
  FLevelPos := 0;
  FLevelCount := 0;
  FReady := nil;
  FLastLevel := 0;
  FDroppedList := nil;
end;

procedure TWhisperUtteranceDetector.AddToCurrent(const ASamples: PSingle; ACount: Integer);
begin
  if FCurCount + ACount > Length(FCur) then
    SetLength(FCur, (FCurCount + ACount) * 2 + WHISPER_SAMPLE_RATE);
  Move(ASamples^, FCur[FCurCount], ACount * SizeOf(Single));
  Inc(FCurCount, ACount);
end;

procedure TWhisperUtteranceDetector.AddToPreRoll(const ASamples: PSingle; ACount: Integer);
var
  N, I: Integer;
  P: PSingle;
begin
  // whole frames before the speech, PreRollMs of them
  N := (FPreRollMs * WHISPER_SAMPLE_RATE div 1000 + WHISPER_DETECT_FRAME - 1) div WHISPER_DETECT_FRAME *
    WHISPER_DETECT_FRAME;
  if N <= 0 then
    Exit;
  if Length(FPre) <> N then
  begin
    SetLength(FPre, N);
    FPrePos := 0;
    FPreCount := 0;
  end;
  P := ASamples;
  for I := 0 to ACount - 1 do
  begin
    FPre[FPrePos] := P^;
    Inc(P);
    FPrePos := (FPrePos + 1) mod N;
    if FPreCount < N then
      Inc(FPreCount);
  end;
end;

procedure TWhisperUtteranceDetector.Finish(ALength: Integer; ACutOff: Boolean);
var
  U: TWhisperUtterance;
  Mean, Variation: Double;
  Drop: TWhisperDroppedUtterance;
begin
  // how much the speech frames' levels vary (a machine hardly does)
  Variation := 1;
  if FCurLevelSum > 0 then
  begin
    Mean := FCurLevelSum / FCurLevelFrames;
    Variation := FCurLevelSquares / FCurLevelFrames - Sqr(Mean);
    if Variation < 0 then
      Variation := 0;
    Variation := Sqrt(Variation) / Mean;
  end;
  if (FCurSpeechFrames * WHISPER_DETECT_FRAME * 1000 div WHISPER_SAMPLE_RATE >= FMinSpeechMs) and
    (Variation >= FMinVariation) then
  begin
    U.Samples := Copy(FCur, 0, ALength);
    U.StartSeconds := FCurStart / WHISPER_SAMPLE_RATE;
    U.SpeechSeconds := FCurSpeechFrames * WHISPER_DETECT_FRAME / WHISPER_SAMPLE_RATE;
    U.Continued := FContinue;
    U.CutOff := ACutOff;
    SetLength(FReady, Length(FReady) + 1);
    FReady[High(FReady)] := U;
  end
  else
  begin
    Drop.StartSeconds := FCurStart / WHISPER_SAMPLE_RATE;
    Drop.Seconds := ALength / WHISPER_SAMPLE_RATE;
    Drop.SpeechSeconds := FCurSpeechFrames * WHISPER_DETECT_FRAME / WHISPER_SAMPLE_RATE;
    Drop.Variation := Variation;
    if Variation < FMinVariation then
      Drop.Reason := wdrSteady
    else
      Drop.Reason := wdrTooShort;
    if FCurSpeechFrames * WHISPER_DETECT_FRAME * 1000 div WHISPER_SAMPLE_RATE < FMinSpeechMs then
      Drop.Reason := wdrTooShort;
    SetLength(FDroppedList, Length(FDroppedList) + 1);
    FDroppedList[High(FDroppedList)] := Drop;
  end;
  FContinue := ACutOff;
  FInSpeech := ACutOff;
  FCur := nil;
  FCurCount := 0;
  FCurSpeechEnd := 0;
  FCurSpeechFrames := 0;
  FCurLevelSum := 0;
  FCurLevelSquares := 0;
  FCurLevelFrames := 0;
  FQuiet := 0;
end;

procedure TWhisperUtteranceDetector.Frame(const AFrame: PSingle);
var
  I, Bits, Count, MaxSamples, Tail: Integer;
  Sum, Rms, Threshold: Double;
  P: PSingle;
  Speech: Boolean;
begin
  Sum := 0;
  P := AFrame;
  for I := 0 to WHISPER_DETECT_FRAME - 1 do
  begin
    Sum := Sum + Sqr(P^);
    Inc(P);
  end;
  Rms := Sqrt(Sum / WHISPER_DETECT_FRAME);
  FLastLevel := Rms;
  // the noise floor: the quietest frame of the last NOISE_FRAMES, this
  // one included (speech has gaps between words; a steady hum has none)
  FLevels[FLevelPos] := Rms;
  FLevelPos := (FLevelPos + 1) mod NOISE_FRAMES;
  if FLevelCount < NOISE_FRAMES then
    Inc(FLevelCount);
  FNoise := Rms;
  for I := 0 to FLevelCount - 1 do
    if FLevels[I] < FNoise then
      FNoise := FLevels[I];
  Threshold := FNoise * FSpeechFactor;
  if Threshold < FMinLevel then
    Threshold := FMinLevel;
  Speech := Rms >= Threshold;
  FRecent := ((FRecent shl 1) or Ord(Speech)) and ((1 shl START_WINDOW) - 1);
  Inc(FFrames);
  if not FInSpeech then
  begin
    Bits := 0;
    for I := 0 to START_WINDOW - 1 do
      if (FRecent shr I) and 1 = 1 then
        Inc(Bits);
    if Bits >= START_FRAMES then
    begin
      // speech: the pre-roll first (it already holds the frames that
      // counted), then this frame
      FInSpeech := True;
      FCur := nil;
      FCurCount := 0;
      Count := FPreCount;
      FCurStart := FFrames * WHISPER_DETECT_FRAME - WHISPER_DETECT_FRAME - Count;
      if FCurStart < 0 then
        FCurStart := 0;
      SetLength(FCur, Count + WHISPER_SAMPLE_RATE);
      for I := 0 to Count - 1 do
        FCur[I] := FPre[(FPrePos - Count + I + 2 * Length(FPre)) mod Length(FPre)];
      FCurCount := Count;
      FCurSpeechFrames := Bits - 1;
      FPreCount := 0;
      FPrePos := 0;
    end
    else
    begin
      AddToPreRoll(AFrame, WHISPER_DETECT_FRAME);
      Exit;
    end;
  end
  else if FContinue and (FCurCount = 0) then
    FCurStart := FFrames * WHISPER_DETECT_FRAME - WHISPER_DETECT_FRAME;
  AddToCurrent(AFrame, WHISPER_DETECT_FRAME);
  if Speech then
  begin
    Inc(FCurSpeechFrames);
    FCurLevelSum := FCurLevelSum + Rms;
    FCurLevelSquares := FCurLevelSquares + Sqr(Rms);
    Inc(FCurLevelFrames);
    FCurSpeechEnd := FCurCount;
    FQuiet := 0;
  end
  else
    Inc(FQuiet);
  MaxSamples := Round(FMaxSeconds * WHISPER_SAMPLE_RATE);
  Tail := FTailMs * WHISPER_SAMPLE_RATE div 1000;
  if FQuiet * WHISPER_DETECT_FRAME * 1000 div WHISPER_SAMPLE_RATE >= FEndSilenceMs then
  begin
    if FCurSpeechEnd + Tail < FCurCount then
      Finish(FCurSpeechEnd + Tail, False)
    else
      Finish(FCurCount, False);
  end
  else if FCurCount >= MaxSamples then
    Finish(FCurCount, True);
end;

procedure TWhisperUtteranceDetector.Feed(const ASamples: TWhisperSamples; ACount: Integer);
var
  I, N: Integer;
begin
  if ACount > Length(ASamples) then
    ACount := Length(ASamples);
  I := 0;
  // finish a partial frame first
  if FPartCount > 0 then
  begin
    N := WHISPER_DETECT_FRAME - FPartCount;
    if N > ACount then
      N := ACount;
    Move(ASamples[0], FPart[FPartCount], N * SizeOf(Single));
    Inc(FPartCount, N);
    Inc(I, N);
    if FPartCount = WHISPER_DETECT_FRAME then
    begin
      Frame(@FPart[0]);
      FPartCount := 0;
    end;
  end;
  while I + WHISPER_DETECT_FRAME <= ACount do
  begin
    Frame(@ASamples[I]);
    Inc(I, WHISPER_DETECT_FRAME);
  end;
  if I < ACount then
  begin
    Move(ASamples[I], FPart[0], (ACount - I) * SizeOf(Single));
    FPartCount := ACount - I;
  end;
end;

procedure TWhisperUtteranceDetector.Flush;
begin
  if FInSpeech and (FCurCount > 0) then
    Finish(FCurCount, False);
  FInSpeech := False;
  FContinue := False;
end;

function TWhisperUtteranceDetector.Next(out AUtterance: TWhisperUtterance): Boolean;
begin
  Result := Length(FReady) > 0;
  if not Result then
  begin
    AUtterance := Default(TWhisperUtterance);
    Exit;
  end;
  AUtterance := FReady[0];
  Delete(FReady, 0, 1);
end;

function TWhisperUtteranceDetector.Speaking: Boolean;
begin
  Result := FInSpeech;
end;

function TWhisperUtteranceDetector.NextDropped(out ADropped: TWhisperDroppedUtterance): Boolean;
begin
  Result := Length(FDroppedList) > 0;
  if not Result then
  begin
    ADropped := Default(TWhisperDroppedUtterance);
    Exit;
  end;
  ADropped := FDroppedList[0];
  Delete(FDroppedList, 0, 1);
end;

{ TListenThread }

constructor TListenThread.Create(AOwner: TWhisperListener);
begin
  inherited Create(True);
  FOwner := AOwner;
  FreeOnTerminate := False;
end;

procedure TListenThread.Execute;
const
  { How often the microphone's buffer is read, ms. }
  POLL_MS = 20;
var
  Cap: TWhisperCapture;
  Buf: TWhisperSamples;
  N: Integer;
  WasSpeaking: Boolean;
  U: TWhisperUtterance;
  Heard: TWhisperHeard;
  Det: TWhisperUtteranceDetector;
  Dropped: TWhisperDroppedUtterance;
  Quiet: Int64;
  QuietFired: Boolean;

  { Transcribes and reports every finished utterance, then the dropped. }
  procedure Report;
  begin
    while Det.Next(U) do
    begin
      Heard.Utterance := U;
      Heard.Clip := WhisperTranscribeClip(FOwner.FModel, U.Samples, FOwner.FLanguage, FOwner.FPrompt,
        FOwner.FWords);
      if Assigned(FOwner.FOnHeard) then
        FOwner.FOnHeard(FOwner, Heard);
      // the quiet is counted again from here
      Quiet := 0;
      QuietFired := False;
    end;
    while Det.NextDropped(Dropped) do
      if Assigned(FOwner.FOnDropped) then
        FOwner.FOnDropped(FOwner, Dropped);
  end;

begin
  Det := FOwner.FDetector;
  Cap := nil;
  Buf := nil;
  try
    try
      Cap := TWhisperCapture.Create(FOwner.FLib, FOwner.FDeviceIndex);
      FOwner.FDeviceRate := Cap.DeviceRate;
      Det.Reset;
      Cap.Start;
      SetLength(Buf, WHISPER_SAMPLE_RATE);
      WasSpeaking := False;
      Quiet := 0;
      QuietFired := False;
      while not Terminated do
      begin
        N := Cap.Read(Buf, Length(Buf));
        if N = 0 then
        begin
          Sleep(POLL_MS);
          Continue;
        end;
        Det.Feed(Buf, N);
        if Det.Speaking and not WasSpeaking and Assigned(FOwner.FOnSpeechStart) then
          FOwner.FOnSpeechStart(FOwner, Det.FCurStart / WHISPER_SAMPLE_RATE);
        WasSpeaking := Det.Speaking;
        // quiet: no speech for QuietSeconds - once per stretch
        if Det.Speaking then
        begin
          Quiet := 0;
          QuietFired := False;
        end
        else
          Inc(Quiet, N);
        Report;
        if not QuietFired and (FOwner.FQuietSeconds > 0) and
          (Quiet >= Round(FOwner.FQuietSeconds * WHISPER_SAMPLE_RATE)) then
        begin
          QuietFired := True;
          if Assigned(FOwner.FOnQuiet) then
            FOwner.FOnQuiet(FOwner, Quiet / WHISPER_SAMPLE_RATE);
        end;
      end;
      // what was recorded before Stop, then what was being said
      Cap.Stop;
      repeat
        N := Cap.Read(Buf, Length(Buf));
        if N > 0 then
          Det.Feed(Buf, N);
      until N = 0;
      Det.Flush;
      Report;
      FOwner.FDropped := Cap.Dropped;
    except
      on E: Exception do
        if Assigned(FOwner.FOnError) then
          FOwner.FOnError(FOwner, E.Message);
    end;
  finally
    Cap.Free;
  end;
end;

{ TWhisperListener }

constructor TWhisperListener.Create(AModel: TWhisperModel; ALib: TWhisperCaptureLib);
begin
  inherited Create;
  FModel := AModel;
  FLib := ALib;
  FDetector := TWhisperUtteranceDetector.Create;
  FDeviceIndex := -1;
  FLanguage := 'en';
  FQuietSeconds := 3;
end;

destructor TWhisperListener.Destroy;
begin
  Stop;
  FDetector.Free;
  inherited;
end;

procedure TWhisperListener.Start;
var
  Probe: TWhisperCapture;
begin
  if FThread <> nil then
    Exit;
  // open once here, so a device that cannot be opened raises in the caller
  // (and DeviceRate is known when Start returns)
  Probe := TWhisperCapture.Create(FLib, FDeviceIndex);
  try
    FDeviceRate := Probe.DeviceRate;
  finally
    Probe.Free;
  end;
  FDropped := 0;
  FThread := TListenThread.Create(Self);
  FThread.Start;
end;

procedure TWhisperListener.Stop;
begin
  if FThread = nil then
    Exit;
  FThread.Terminate;
  FThread.WaitFor;
  FreeAndNil(FThread);
end;

function TWhisperListener.Listening: Boolean;
begin
  Result := (FThread <> nil) and not FThread.Finished;
end;

end.
