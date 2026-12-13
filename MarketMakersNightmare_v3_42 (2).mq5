//+------------------------------------------------------------------+
//|              MARKET MAKERS NIGHTMARE                             |
//|                  by Pontsho Phefadi                              |
//|   AMD · Kill Zones · FVG · OB · Asia Range · Liquidity Engine   |
//|   OTE · MSS · CISD · Alerts · Multi-Zone Execution Engine       |
//|   PDH/PDL · PWH/PWL · PMH/PML · EQH/EQL · SA Broker v3.42      |
//+------------------------------------------------------------------+
#property copyright "Market Makers Nightmare © Pontsho Phefadi"
#property version   "3.42"
#property strict

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>

CTrade        trade;
CPositionInfo posInfo;

//════════════════════════════════════════════════════════════════════
//  INPUTS
//════════════════════════════════════════════════════════════════════

input group "═══ INSTRUMENT ═══"
input string TradingSymbol        = "XAUUSD";
input bool   UseChartSymbol       = true;
input bool   UseInstrumentPreset  = true;  // Auto-configure settings for detected symbol
                                            // Override: false = use manual inputs as-is

input group "═══ SCALP MODE ═══"
input bool   ScalpMode             = false;  // Aggressive scalping: scales lookbacks/limits for M1 structure
input int    Scalp_MaxTradesPerDay = 60;     // Replaces MaxTradesPerDay when ScalpMode is on
input int    Scalp_CooldownSeconds = 20;     // Replaces EntryCooldownSeconds when ScalpMode is on
input int    Scalp_SwingLookback   = 60;     // Replaces OTE_SwingLookback (more M1 bars needed for a real swing)
input int    Scalp_CISDLookback    = 8;      // Replaces CISD_Lookback
input int    Scalp_OBLookback      = 40;     // Replaces OB_Lookback
input int    Scalp_FVGLookback     = 40;     // Replaces FVG_Lookback
input int    Scalp_NEE_OBLookback  = 40;     // Replaces NEE_OB_Lookback
input int    Scalp_NEE_FVGLookback = 40;     // Replaces NEE_FVG_Lookback
input int    Scalp_PendingExpiry   = 15;     // Replaces NEE_PendingExpiryBars (M1 candles — ~15 min)
input int    Scalp_SetupExpirySec  = 900;    // Replaces SetupExpirySeconds (15 min, legacy path)

input group "═══ SCALP MSS RETEST (GOLD) ═══"
// Gold-specific: after CISD+MSS, price retests the MSS break level (not the deep OTE).
// When enabled, NEE places the limit at the MSS level or nearest FVG/OB at that level.
input bool   Scalp_MSSRetestMode   = true;   // Place limit at MSS/CISD retest instead of deep OTE
input int    Scalp_MSSRetestBuffer = 5;      // Points inside MSS level for the limit (closer = better fill)
input int    Scalp_MSSFVGRadius    = 80;     // Search radius (points) around MSS level for FVG/OB confluence
input bool   Scalp_PreferFVGatMSS  = true;  // Prefer FVG/OB over raw MSS level when within radius

input group "═══ RISK MANAGEMENT ═══"
// ── How lot size is calculated ────────────────────────────────────
// RISK_PERCENT     : EA auto-sizes lot so you risk X% of balance per trade (recommended)
// RISK_FIXED_AMOUNT: You risk a fixed currency amount per trade (e.g. R100 always)
// RISK_FIXED_LOT   : You set the lot manually (advanced — you manage sizing yourself)
enum ENUM_RISK_MODE { RISK_PERCENT=0, RISK_FIXED_AMOUNT=1, RISK_FIXED_LOT=2 };
input ENUM_RISK_MODE RiskMode         = RISK_PERCENT;  // Lot sizing method
input double RiskPercent              = 1.0;           // % of balance per trade  [RISK_PERCENT]
input double RiskFixedAmount          = 100.0;         // Fixed amount per trade  [RISK_FIXED_AMOUNT]
input double FixedLotSize             = 0.01;          // Manual lot size         [RISK_FIXED_LOT]
input double MaxLotCap                = 5.0;           // Hard cap — never exceed this lot regardless of calculation
input double StopLossPoints           = 300;           // Fixed SL (pts) — used when UseATR_SL=false
input double TakeProfitRatio          = 3.0;           // TP = SL × this ratio (e.g. 3.0 = 1:3 RR)

input group "═══ PROTECTION ═══"
// Halts new trades when any limit is hit. Auto-resumes next trading day.
input double DailyLossLimitPct        = 3.0;           // Stop trading if day loss > X% of start balance (0=off)
input double DailyLossLimitAmount     = 0.0;           // Stop trading if day loss > X (currency, 0=off)
input int    MaxConsecutiveLosses     = 3;             // Pause after X straight SL hits (0=off)
input bool   ResumeNextDay            = true;          // Auto-resume protection on new day

input group "═══ EXECUTION FIX ═══"
input bool   AutoFillMode         = true;   // Auto-detect broker fill mode (fixes most rejections)
input double ZoneTolerance        = 30.0;   // Points outside zone still accepted (buffer)
input bool   SkipOTEAtExecution   = true;   // Skip OTE re-check at execution — price is already in zone
input bool   SkipM5AtExecution    = true;   // Skip M5 confirmation — execute on zone touch
input bool   SkipM1AtExecution    = false;  // Skip M1 trigger (set true = fire on zone touch alone)
input int    SetupExpirySeconds   = 3600;   // Zone stays active for 1 hour
input int    MaxPendingZones      = 5;      // Max simultaneous zones to monitor
input int    OrderRetryCount      = 3;      // Retry order this many times on retriable errors
input int    OrderRetryDelayMS    = 500;    // Delay between retries in milliseconds
input bool   EnforceMinStopLevel  = true;   // Auto-adjust SL/TP to broker minimum stop distance
input bool   LogExecutionDetail   = true;   // Print detailed execution log to MT5 journal

input group "═══ EXECUTION PRECISION ═══"
input bool   UseATR_SL            = true;   // Dynamic SL from ATR — adapts to volatility
input int    ATR_Period           = 14;      // ATR period
input double ATR_Multiplier       = 1.5;    // SL = ATR × multiplier (1.5 = balanced)
input bool   UseLimitOrders       = false;  // Place limit order at zone edge (no slippage)
input int    LimitOrderExpiryBars = 3;      // Cancel unfilled limit after X M1 bars
input bool   ZoneQualityFilter    = true;   // Only enter if price is in better 60% of zone
input double ZoneQualityPct       = 0.60;   // 0.60 = entry must be within best 60% of zone
input int    SpreadWaitSeconds    = 10;     // Wait up to X sec for spread to tighten
input double MaxATR_SpreadRatio   = 0.30;   // Block if spread > ATR × this (catches news spikes)
input bool   UseTickRefresh       = true;   // Refresh price via SymbolInfoTick() before order


input group "═══ MULTI-TIMEFRAME EXECUTION ═══"
input ENUM_TIMEFRAMES StructureTF = PERIOD_M1;
input ENUM_TIMEFRAMES ConfirmTF   = PERIOD_M1;
input ENUM_TIMEFRAMES ExecutionTF = PERIOD_M1;
input bool   UseM5Confirmation    = true;
input bool   UseM1EntryTrigger    = true;
input int    CandleConfirmCount   = 2;
input int    EntryCooldownSeconds = 120;
input int    MaxSpreadPoints      = 300;
input int    MaxSlippagePoints    = 30;
input bool   UseBreakeven         = true;
input double BreakevenTriggerRR   = 1.0;
input bool   UseTrailingStop      = false;
input double TrailingStopPoints   = 150;

input group "═══ OTE — OPTIMUM TRADE ENTRY ═══"
input bool   UseOTE               = true;
input double OTE_FibLow           = 0.705;  // Refined OTE entry: 70.5% (was 62%)
input double OTE_FibHigh          = 0.79;   // OTE upper bound: 79%
input int    OTE_SwingLookback    = 30;
input bool   DrawOTEZone          = true;
input color  ClrOTE               = C'0,160,80';

input group "═══ MSS — MARKET STRUCTURE SHIFT ═══"
input bool   UseMSS               = true;
input int    MSS_SwingLookback    = 15;
input int    MSS_MinBreakPoints   = 10;
input bool   DrawMSSLine          = true;
input color  ClrMSSBull           = C'0,200,100';
input color  ClrMSSBear           = C'200,50,50';

input group "═══ CISD — CHANGE IN STATE OF DELIVERY ═══"
input bool   UseCISD              = true;
input bool   CISDRequiresMSS      = false;
input int    CISD_Lookback        = 5;
input double CISD_MinBodyPct      = 40.0;
input bool   DrawCISDArrow        = true;
input color  ClrCISDBull          = C'0,255,180';
input color  ClrCISDBear          = C'255,80,180';

input group "═══ NEW ENTRY ENGINE (Sequential: Sweep→CISD→MSS→OTE→OB/FVG) ═══"
input bool   UseNewEntryEngine     = true;   // startup default — false = legacy multi-zone/market path. Switchable live via the Engine row on the dashboard.
input int    NEE_OB_Lookback       = 25;     // bars to search for OB candidates near OTE
input int    NEE_FVG_Lookback      = 25;     // bars to search for FVG candidates near OTE
input double NEE_SL_BufferPoints   = 20.0;   // extra points behind swing for SL
input int    NEE_PendingExpiryBars = 48;     // cancel unfilled pending order after X StructureTF candles
input bool   NEE_CancelOnMSSInvalid= true;   // cancel pending order if MSS / swing invalidated
input bool   NEE_OneSetupAtATime   = true;   // only one active NEE setup/pending order at once

input group "═══ NEE TAKE-PROFIT LADDER (TP1/TP2 partial close, TP3 final) ═══"
input bool   NEE_UseTPLadder        = true;   // false = legacy single-TP behaviour below
input double NEE_TP1_Partial        = 0.50;   // fraction of position closed at TP1 (0.50 = 50%)
input double NEE_TP2_Partial        = 0.50;   // fraction of REMAINING position closed at TP2 (0.50 = 50% of what's left)
input double NEE_LiqAlignTolerance  = 0.35;   // if opposing liquidity is within this fraction of the
                                               // TP3 swing-extension distance (closer to entry), align
                                               // the final close with liquidity instead of -3 extension
input double Gold_TP_FloorPoints    = 200;    // Gold fallback floor: final TP at least this many points out
input double Forex_TP_FloorPips     = 100;    // Forex fallback floor: final TP at least this many pips out
                                               // (1 pip = 10 points on a 5-digit broker, 1 point on a 3-digit JPY pair)
input bool   NEE_TPAtOpposingLiq   = true;   // [legacy, used only if NEE_UseTPLadder=false] TP at opposing liquidity
input bool   NEE_TPFixedRR         = true;   // [legacy] TP at fixed RR if no liquidity target
input double NEE_FixedRR           = 3.0;    // [legacy] RR used for fallback
input bool   NEE_ShowDashboard     = true;   // show NEE block on dashboard
input bool   NEE_JournalVerbose    = true;   // print step-by-step journal messages

input group "═══ MARKET MAKER MODEL ═══"
input bool   UseMMModel           = true;   // Require MM Buy/Sell model confirmation
input bool   DrawMMArrow          = true;   // Draw model arrow on chart at sweep point
input color  ClrMMBuy             = C'0,255,150';   // MM Buy model arrow colour
input color  ClrMMSell            = C'255,100,100'; // MM Sell model arrow colour
input string MMBPFX               = "MMN_MM_";     // Object prefix for MM markings

input group "═══ PREMIUM / DISCOUNT ═══"
// Premium = above 50% equilibrium (sell from here)
// Discount = below 50% equilibrium (buy from here)
// Reference range = most recent swing high → swing low on M15
input bool   UsePremiumDiscount   = true;   // Filter entries by PD zone
input bool   DrawPDLines          = true;   // Draw EQ, premium, discount on chart
input color  ClrEquilibrium       = C'255,215,0';    // 50% EQ line colour
input color  ClrPremium           = C'220,80,80';    // Premium zone tint
input color  ClrDiscount          = C'80,200,120';   // Discount zone tint
input string PDPFX                = "MMN_PD_";

input group "═══ ICT SILVER BULLET ═══"
input bool   UseICTSilverBullet             = true;   // Require ICT Silver Bullet confirmation
input bool   SilverBullet_RequireMMModel    = true;   // require active MM Buy/Sell model
input bool   SilverBullet_RequireAsiaOverlap = true;  // require OTE to overlap the Asia range

input group "═══ INDUCEMENT ═══"
// Inducement = small equal highs/lows that price raids BEFORE the real move
// After inducement is swept the EA looks for the MM model to confirm direction
input bool   UseInducement        = true;
input int    IDM_Lookback         = 20;     // H1 bars to scan for inducement
input double IDM_Tolerance        = 5.0;    // Points tolerance for "equal" highs/lows
input bool   DrawIDMLines         = true;
input color  ClrIDM_Bull          = C'255,200,80';   // Bullish inducement (swept lows)
input color  ClrIDM_Bear          = C'180,100,255';  // Bearish inducement (swept highs)
input string IDMPFX               = "MMN_IDM_";

input group "═══ ASIA SESSION BOX ═══"
input bool   DrawAsiaSessionBox   = true;
input color  ClrAsiaBoxBorder     = C'100,140,200';
input color  ClrAsiaBoxFill       = C'20,30,60';
input int    AsiaBoxWidth         = 1;               // Border width
input string ABPFX                = "MMN_ASIA_";

input group "═══ ICT MODEL SETTINGS ═══"
input int    FVG_Lookback         = 10;
input int    OB_Lookback          = 20;
input double FVG_MinSize          = 50.0;
input bool   UseAsiaRange         = true;
input bool   UseLondonKZ          = true;
input bool   UseNYKZ              = true;
input int    MagicNumber          = 20220101;

input group "═══ LIQUIDITY ENGINE ═══"
input bool   UsePrevDayHL         = true;
input bool   UsePrevWeekHL        = true;
input bool   UsePrevMonthHL       = true;
input bool   UsePrevSessionHL     = true;   // include prior session H/L as liquidity targets
input bool   UseCurrentDayHighLow = true;   // include today's HOD/LOD as liquidity targets
input bool   RequireSessionConfluence = true; // entry only if zone aligns with session H/L or HOD/LOD
input bool   RequireOTEOverlapAsia    = true; // NEE only: require OTE to overlap current Asia range
input bool   RequireStricterEntryValidation = true; // stricter M1/M5/M1 quality checks
input bool   UseEqualHL           = true;
input double EQL_Tolerance        = 50.0;
input int    EQL_Lookback         = 50;
input bool   RequireLiqSweep      = true;
input bool   DrawLiqLines         = true;
input bool   UseTPAtLiquidity     = true;
input bool   CloseTradesAtAsiaStart = true; // close all EA trades when Asia session starts

input group "═══ BIAS ALIGNMENT FILTER ═══"
// When RequireBiasAlignment is true the EA only opens a trade when the
// H4 AND Daily bias BOTH agree with the trade direction.
// Example: for a BUY → H4 must be Bullish AND Daily must be Bullish.
// If either opposes, the trade is skipped and the reason shown on dashboard.
input bool   RequireBiasAlignment = true;   // Master switch — enforce H4 + 1D alignment
input bool   AllowNeutralBias     = false;  // Allow neutral (0) bias as "not opposing"
                                            //   false = strict: neutral blocks the trade
                                            //   true  = lenient: only OPPOSING bias blocks
input int    MaxTradesPerDay      = 10;

input group "═══ SESSION TIMES — SAST (UTC+2) ═══"
input int BrokerOffsetFromSAST    = -2;
input int AsiaStartHour           =  19;    // Asia session start  19:00 SAST (real session open)
input int AsiaEndHour             =  6;    // Asia session end    06:00 SAST
input int LondonStartHour         =  9;
input int LondonEndHour           = 12;
input int NewYorkStartHour        = 15;
input int NewYorkEndHour          = 17;
input int NYPMStartHour           = 19;
input int NYPMEndHour             = 20;
input bool UseNYPMSession         = true;

input group "═══ JUDAS SWING DETECTION ═══"
input bool   UseJudasSwing         = true;   // detect false moves at London/NY open
input int    JudasWatchBars        = 8;      // how many StructureTF candles after session open to watch (e.g. 8 x M15 = 2h)
input double JudasMinSweepPoints   = 20.0;   // sweep beyond Asia H/L must exceed this many points (filters noise)
input double JudasMinReversalPct   = 0.50;   // reversal must retrace at least this fraction back through the Asia range
input bool   DrawJudasSwing        = true;   // draw the sweep + reversal arrows/box on chart
input color  ClrJudasBull          = C'0,200,255';
input color  ClrJudasBear          = C'255,120,0';

input group "═══ ALERTS — MSS & CISD ═══"
input bool   AlertPopup           = true;    // MT5 popup dialog alert
input bool   AlertPush            = true;    // Push notification to MT5 mobile app
input bool   AlertEmail           = false;   // Email alert (configure SMTP in MT5 options)
input bool   AlertSound           = true;    // Play sound
input string SoundMSS_Bull        = "alert.wav";   // Sound for bullish MSS
input string SoundMSS_Bear        = "alert2.wav";  // Sound for bearish MSS
input string SoundCISD_Bull       = "news.wav";    // Sound for bullish CISD
input string SoundCISD_Bear       = "stops.wav";   // Sound for bearish CISD
input bool   AlertOnlyInKillZone  = false;   // Only alert when inside a Kill Zone
input bool   AlertRepeat          = false;   // Re-alert if same signal re-fires

input group "═══ PERFORMANCE & REFRESH ═══"
input int    DashRefreshMS        = 500;     // Dashboard redraw interval (ms) — lower = smoother, higher = faster
input int    TradeManageMS        = 200;     // Trade management check interval (ms)
input bool   UseDirtyFlag         = true;    // Only redraw when values actually changed
input bool   CacheChartObjects    = true;    // Skip object property write if value unchanged

input group "═══ DASHBOARD ═══"
input int    DashX                = 20;
input int    DashY                = 30;
input color  ClrBackground        = C'12,12,22';
input color  ClrBorder            = C'0,180,255';
input color  ClrTitle             = C'0,210,255';
input color  ClrLabel             = C'170,185,210';
input color  ClrValue             = clrWhite;
input color  ClrBull              = C'0,220,120';
input color  ClrBear              = C'220,60,60';
input color  ClrNeutral           = C'140,145,170';
input color  ClrActive            = C'0,220,120';
input color  ClrInactive          = C'65,70,95';
input color  ClrLiqBuyside        = C'255,200,0';
input color  ClrLiqSellside       = C'180,80,255';

//════════════════════════════════════════════════════════════════════
//  STRUCTS
//════════════════════════════════════════════════════════════════════

struct FVG_Zone { double top,bottom; bool bullish,mitigated; datetime formedAt; };
struct OB_Zone  { double top,bottom; bool bullish,mitigated; datetime formedAt; };

struct LiqLevel {
   double price; string label;
   bool   buyside, swept; color clr;
};

struct PendingSetup {
   bool   active, isBuy;
   double zoneTop, zoneBottom, sl, tp;
   string reason;
   datetime createdAt;
};

struct OTE_Zone {
   double swingHigh, swingLow;
   double ote705, ote79;      // refined OTE levels: 70.5% and 79%
   bool   bullish, valid;
};

struct MSS_State {
   bool   bullMSS, bearMSS;
   double bullBreakLevel, bearBreakLevel;
   datetime bullTime, bearTime;
};

struct CISD_State {
   bool     bullCISD, bearCISD;
   double   cisdHigh, cisdLow, cisdClose;
   datetime cisdTime;
   bool     valid;
};

// ── Market Maker Model ────────────────────────────────────────────
// Tracks whether the full MM Buy or MM Sell sequence has been detected
// MMBM: liquidity swept (sell side) → MSS bullish → discount retracement → entry
// MMSM: liquidity swept (buy  side) → MSS bearish → premium retracement  → entry
struct MMModel_State {
   bool   buyModelActive;     // MMBM confirmed
   bool   sellModelActive;    // MMSM confirmed
   double sweepLevel;         // price level that was swept (inducement/liquidity)
   datetime sweepTime;        // when the sweep occurred
   bool   valid;
};

// ── Premium / Discount ────────────────────────────────────────────
struct PD_Zone {
   double rangeHigh;          // top of reference range (recent swing high)
   double rangeLow;           // bottom of reference range (recent swing low)
   double equilibrium;        // 50% of range
   double premiumHigh;        // 100% = rangeHigh
   double premiumLow;         // 50% = equilibrium (upper half = premium)
   double discountHigh;       // 50% = equilibrium (lower half = discount)
   double discountLow;        // 0%  = rangeLow
   bool   valid;
};

// ── Inducement ────────────────────────────────────────────────────
struct IDM_Level {
   double price;
   bool   buyside;            // true = equal highs (buyside IDM), false = equal lows
   bool   swept;              // has price traded through it?
   datetime formed;
};

struct TradeRecord {
   ulong  ticket;
   bool   beMoved;
   double openPrice, sl, tp;

   // ── TP ladder (TP1/TP2 partial closes, TP3 = final) ──────────────
   bool   useLadder;     // true = this trade uses the 3-tier TP ladder
   bool   isBuy;
   double tp1, tp2, tp3; // swing-extension (or liquidity-aligned) price levels
   bool   tp1Done, tp2Done;
   double initialVolume; // volume at trade open, used to size the 50% partial closes
};

// ── NEW ENTRY ENGINE structs ───────────────────────────────────────
// One linear state machine: Sweep -> CISD -> MSS -> Swing(H/L) -> OTE 70.5% ->
// ranked OB (else FVG) -> single Buy/Sell Limit -> monitor till filled/expired/invalidated.

enum NEE_Stage {
   NEE_IDLE,            // nothing detected yet
   NEE_SWEEP_DONE,      // liquidity sweep seen
   NEE_CISD_DONE,       // CISD confirmed after sweep
   NEE_MSS_DONE,        // MSS confirmed after CISD
   NEE_OTE_READY,       // swing captured + 70.5% OTE computed
   NEE_ZONE_SELECTED,   // OB or FVG chosen nearest to OTE
   NEE_ORDER_PLACED     // pending limit order live in the market
};

struct NEE_Candidate {
   double top, bottom;     // zone boundaries
   bool   isOB;            // true = Order Block, false = FVG
   double distToOTE;       // |midpoint - ote705|, used for ranking
};

struct NEE_Setup {
   bool       active;          // a setup is currently being tracked (any stage > IDLE)
   bool       isBuy;
   NEE_Stage  stage;

   // remembered swing used to derive this OTE — locked once OTE is computed
   double     swingHigh, swingLow;
   datetime   swingHighTime, swingLowTime;

   double     ote705, ote79;          // refined OTE bounds (70.5% / 79%)

   NEE_Candidate zone;                // selected OB or FVG
   bool       zoneIsValid;

   double     entry;                  // pre-computed entry price (MSS Retest Mode) or 0 for standard path
   double     entryPrice;             // limit price actually sent to broker
   double     sl, tp;
   double     tp1, tp2, tp3;          // swing-extension / liquidity-aligned TP ladder
   ulong      pendingTicket;          // order ticket of the live pending order
   datetime   createdAt;              // when sweep/CISD/MSS chain started
   datetime   orderPlacedBar;         // StructureTF bar time when order was placed (for expiry-by-candles)
   string     journalNote;            // last journal line, shown on dashboard
};

NEE_Setup nee;

FVG_Zone    fvgZones[];
OB_Zone     obZones[];
LiqLevel    liqLevels[];
TradeRecord managedTrades[];
PendingSetup pending;
PendingSetup pendingZones[];
int          pendingZoneCount = 0;
OTE_Zone     currentOTE;
MSS_State    mssState;
CISD_State   cisdState;
MMModel_State mmModel;
PD_Zone      pdZone;
IDM_Level    idmLevels[];
int          idmCount = 0;

//════════════════════════════════════════════════════════════════════
//  GLOBALS
//════════════════════════════════════════════════════════════════════

string   ActiveSymbol   = "";
string   InstrumentType = "";
double   AsiaHigh = 0, AsiaLow = 0;
datetime AsiaRangeDate  = 0;
datetime LastAsiaCloseDate = 0;

// ── Judas Swing detection state ──────────────────────────────────
// A Judas swing = a false move at session open that sweeps beyond the
// Asia high/low, then reverses back through the Asia range — the
// reversal direction is the (informational) signal.
struct JudasSwing {
   bool     active;        // currently watching a session-open window
   bool     sweepSeen;      // price has swept beyond Asia H or L
   bool     sweptHigh;      // true = swept Asia high (bearish Judas candidate), false = swept Asia low (bullish candidate)
   double   sweepExtreme;   // the furthest point reached during the sweep
   datetime sweepTime;
   bool     confirmed;      // reversal back through Asia range confirmed
   bool     bullish;        // true = bullish Judas (swept low, reversed up), false = bearish
   datetime confirmedTime;
   double   confirmedPrice;
   datetime windowStart;    // session-open bar time this watch began
   int      barsWatched;    // candles elapsed since windowStart
   string   sessionName;    // "London" or "NY AM", for display
   datetime lastSignalDate; // date of the last confirmed signal, to avoid re-alerting same day/session
};
JudasSwing judas;
int      TradesToday    = 0;
datetime LastTradeDate  = 0;
datetime LastEntryTime  = 0;
string   LastSignal     = "None";
string   NearestTarget  = "---";
string   ExecStatus     = "Initialising...";
string   OTEStatus      = "---";
string   MSSStatus      = "---";
string   CISDStatus     = "---";
string   MMModelStatus  = "---";
string   SilverBulletStatus = "---";
string   PDStatus       = "---";
string   IDMStatus      = "---";

// ── Alert deduplication ───────────────────────────────────────────
double   LastAlertedMSSBull  = 0;
double   LastAlertedMSSBear  = 0;
datetime LastAlertedCISDTime = 0;
string   LastAlertText       = "---";

// ── Dashboard state ───────────────────────────────────────────────
bool     DashMinimized     = false;   // toggle with click on title bar
string   DASH_BTN          = "ICT_V3_MINBTN";  // clickable minimize button name
string   MODE_BTN          = "ICT_V3_MODE";    // clickable engine toggle (NEE ↔ Legacy) — DashRow appends _L/_V
bool     DashboardDirty   = false;   // set true when any state changes — triggers redraw
ulong    LastDashDrawMS    = 0;      // ms timestamp of last dashboard draw
ulong    LastTradeMgmtMS   = 0;      // ms timestamp of last trade management call

// Value cache for dashboard rows — skip object update if text+colour unchanged
string   CachedRowVal[];             // parallel arrays indexed by row slot
color    CachedRowClr[];
int      CacheSlots = 176;           // 176 is the minimum value with zero hash collisions among all 50 row IDs

string PFX  = "ICT_V3_";
string LPFX = "ICT_LIQ_";
string OPFX = "ICT_OTE_";
string MPFX = "ICT_MSS_";
string CPFX = "ICT_CISD_";
string NPFX = "ICT_NEE_";
string JPFX = "ICT_JUDAS_";

// ── Runtime preset variables ─────────────────────────────────────
// These shadow the input values. ApplyInstrumentPreset() overrides
// them when UseInstrumentPreset=true. All strategy code uses _RT vars.
double RT_StopLossPoints     = 300;
double RT_FVG_MinSize        = 50.0;
double RT_EQL_Tolerance      = 50.0;
double RT_ZoneTolerance      = 30.0;
double RT_TrailingStopPoints = 150.0;
int    RT_MaxSpreadPoints    = 300;
int    RT_MaxSlippagePoints  = 30;
int    RT_MSS_MinBreakPoints = 10;
double RT_LotSize            = 0.01;
string RT_PresetName         = "Manual";   // shown in dashboard

// ── Protection state ──────────────────────────────────────────────
double   DailyStartBalance   = 0;      // balance captured at start of each trading day
double   DailyClosedPnL      = 0;      // sum of closed-trade P&L today (balance changes only)
int      ConsecutiveLosses   = 0;      // current straight-SL streak
bool     TradingHalted       = false;  // true = protection triggered, no new entries
string   HaltReason          = "";     // human-readable reason shown on dashboard

// ── Runtime scalp-mode variables ─────────────────────────────────
// Shadow the count/frequency inputs. ApplyScalpMode() overrides them
// when ScalpMode=true; otherwise they pass the manual inputs through.
int    RT_MaxTradesPerDay    = 10;
int    RT_EntryCooldownSec   = 120;
int    RT_OTESwingLookback   = 30;
int    RT_CISDLookback       = 5;
int    RT_OBLookback         = 20;
int    RT_FVGLookback        = 10;
int    RT_NEE_OBLookback     = 25;
int    RT_NEE_FVGLookback    = 25;
int    RT_NEEPendingExpiry   = 48;
int    RT_SetupExpirySec     = 3600;
// MSS Retest Mode — Gold scalp optimisation
bool   RT_MSSRetestMode      = false; // active when ScalpMode+Scalp_MSSRetestMode
int    RT_MSSRetestBuffer    = 5;     // points inside MSS level for limit
int    RT_MSSFVGRadius       = 80;    // point search radius for FVG/OB near MSS
bool   RT_PreferFVGatMSS     = true;  // prefer FVG/OB over bare MSS level
bool   RT_UseNEE             = true;  // live-switchable shadow of UseNewEntryEngine — toggled by clicking the dashboard Engine row

//════════════════════════════════════════════════════════════════════
//  INSTRUMENT HELPERS
//════════════════════════════════════════════════════════════════════

string GetActiveSymbol() { return UseChartSymbol ? Symbol() : TradingSymbol; }

string GetInstrumentType(string sym)
{
   string s = sym; StringToUpper(s);
   if(StringFind(s,"XAU")>=0||StringFind(s,"GOLD")>=0) return "Gold";
   if(StringFind(s,"XAG")>=0||StringFind(s,"SILVER")>=0) return "Silver";
   if(StringFind(s,"NAS")>=0||StringFind(s,"NDX")>=0||StringFind(s,"US100")>=0) return "NAS100";
   if(StringFind(s,"SPX")>=0||StringFind(s,"SP500")>=0||StringFind(s,"US500")>=0) return "SP500";
   if(StringFind(s,"US30")>=0||StringFind(s,"DJ")>=0||StringFind(s,"DOW")>=0)    return "DOW";
   if(StringFind(s,"GBP")>=0) return "GBPUSD";
   if(StringFind(s,"BTC")>=0||StringFind(s,"ETH")>=0) return "Crypto";
   // Remaining: all other forex pairs
   return "Forex";
}

// ── Instrument Preset Engine ─────────────────────────────────────
// Applies optimal settings for each instrument. Called in OnInit()
// after ActiveSymbol and InstrumentType are resolved.
// All RT_ variables are set here — strategy code reads RT_ vars only.

void ApplyInstrumentPreset()
{
   // Start from manual input values as base
   RT_StopLossPoints     = StopLossPoints;
   RT_FVG_MinSize        = FVG_MinSize;
   RT_EQL_Tolerance      = EQL_Tolerance;
   RT_ZoneTolerance      = ZoneTolerance;
   RT_TrailingStopPoints = TrailingStopPoints;
   RT_MaxSpreadPoints    = MaxSpreadPoints;
   RT_MaxSlippagePoints  = MaxSlippagePoints;
   RT_MSS_MinBreakPoints = MSS_MinBreakPoints;
   RT_LotSize            = FixedLotSize;
   RT_PresetName         = "Manual";

   if(!UseInstrumentPreset) {
      Print("MMN: Instrument preset disabled — using manual inputs");
      return;
   }

   // ── XAUUSD — Gold ────────────────────────────────────────────
   if(InstrumentType == "Gold") {
      RT_StopLossPoints     = 300;    // $3.00 per point at 0.01 lot
      RT_FVG_MinSize        = 50.0;   // 50-point minimum FVG ($0.50)
      RT_EQL_Tolerance      = 50.0;   // equal highs within 50 points
      RT_ZoneTolerance      = 30.0;   // entry buffer 30 points
      RT_TrailingStopPoints = 150.0;
      RT_MaxSpreadPoints    = 300;    // gold spreads can be wide during news
      RT_MaxSlippagePoints  = 30;
      RT_MSS_MinBreakPoints = 10;
      RT_LotSize            = 0.01;   // 0.01 lot = ~$3.00 SL on standard account
      RT_PresetName         = "XAUUSD (Gold)";
   }

   // ── GBPUSD — British Pound ────────────────────────────────────
   else if(InstrumentType == "GBPUSD") {
      RT_StopLossPoints     = 120;    // 12 pips on 5-digit broker
      RT_FVG_MinSize        = 5.0;    // 0.5 pip minimum FVG
      RT_EQL_Tolerance      = 8.0;    // equal highs within 0.8 pip
      RT_ZoneTolerance      = 5.0;    // entry buffer 0.5 pip
      RT_TrailingStopPoints = 60.0;   // 6 pip trail
      RT_MaxSpreadPoints    = 30;     // reject if spread > 3 pips
      RT_MaxSlippagePoints  = 5;      // tight slippage for forex
      RT_MSS_MinBreakPoints = 3;      // MSS break 0.3 pip
      RT_LotSize            = 0.10;   // 0.10 lot standard forex
      RT_PresetName         = "GBPUSD (Forex)";
   }

   // ── NAS100 — Nasdaq 100 ───────────────────────────────────────
   else if(InstrumentType == "NAS100") {
      // NAS100 point value varies by broker
      // Exness/Tickmill: 1 point = $1 at 1 lot, so 0.01 lot = $0.01/pt
      // Use larger SL to account for NAS100 volatility
      RT_StopLossPoints     = 500;    // 5-point move on index
      RT_FVG_MinSize        = 100.0;  // FVG must be at least 1 full point wide
      RT_EQL_Tolerance      = 80.0;   // equal highs within 0.8 pts
      RT_ZoneTolerance      = 50.0;   // entry buffer 0.5 pts
      RT_TrailingStopPoints = 250.0;  // 2.5 pt trailing stop
      RT_MaxSpreadPoints    = 400;    // NAS100 spread can be 0.5-2 pts
      RT_MaxSlippagePoints  = 50;     // index slippage can be higher
      RT_MSS_MinBreakPoints = 20;     // MSS must break by 0.2 pts
      RT_LotSize            = 0.01;   // 0.01 lot on NAS100
      RT_PresetName         = "NAS100 (Index)";
   }

   // ── Other Forex (EURUSD, USDJPY, etc.) ───────────────────────
   else if(InstrumentType == "Forex") {
      RT_StopLossPoints     = 100;    // 10 pips
      RT_FVG_MinSize        = 5.0;
      RT_EQL_Tolerance      = 8.0;
      RT_ZoneTolerance      = 5.0;
      RT_TrailingStopPoints = 50.0;
      RT_MaxSpreadPoints    = 30;
      RT_MaxSlippagePoints  = 5;
      RT_MSS_MinBreakPoints = 3;
      RT_LotSize            = 0.10;
      RT_PresetName         = "Forex (Generic)";
   }

   // ── Other Indices (SP500, DOW) ────────────────────────────────
   else if(InstrumentType == "SP500" || InstrumentType == "DOW") {
      RT_StopLossPoints     = 400;
      RT_FVG_MinSize        = 80.0;
      RT_EQL_Tolerance      = 60.0;
      RT_ZoneTolerance      = 40.0;
      RT_TrailingStopPoints = 200.0;
      RT_MaxSpreadPoints    = 400;
      RT_MaxSlippagePoints  = 40;
      RT_MSS_MinBreakPoints = 15;
      RT_LotSize            = 0.01;
      RT_PresetName         = InstrumentType + " (Index)";
   }

   Print("MMN Preset applied: ", RT_PresetName,
         " | SL:", RT_StopLossPoints,
         " | Spread:", RT_MaxSpreadPoints,
         " | FVG:", RT_FVG_MinSize,
         " | Lot:", RT_LotSize);
}

double GetPoint()  { return SymbolInfoDouble(ActiveSymbol, SYMBOL_POINT); }
double GetBid()    { return SymbolInfoDouble(ActiveSymbol, SYMBOL_BID); }
double GetAsk()    { return SymbolInfoDouble(ActiveSymbol, SYMBOL_ASK); }
long   GetSpread() { return SymbolInfoInteger(ActiveSymbol, SYMBOL_SPREAD); }

void ApplyScalpMode()
{
   // Start from manual inputs as base
   RT_MaxTradesPerDay  = MaxTradesPerDay;
   RT_EntryCooldownSec = EntryCooldownSeconds;
   RT_OTESwingLookback = OTE_SwingLookback;
   RT_CISDLookback     = CISD_Lookback;
   RT_OBLookback       = OB_Lookback;
   RT_FVGLookback      = FVG_Lookback;
   RT_NEE_OBLookback   = NEE_OB_Lookback;
   RT_NEE_FVGLookback  = NEE_FVG_Lookback;
   RT_NEEPendingExpiry = NEE_PendingExpiryBars;
   RT_SetupExpirySec   = SetupExpirySeconds;

   if(!ScalpMode) {
      Print("MMN: Scalp Mode disabled — using manual lookback/frequency inputs");
      return;
   }

   RT_MaxTradesPerDay  = Scalp_MaxTradesPerDay;
   RT_EntryCooldownSec = Scalp_CooldownSeconds;
   RT_OTESwingLookback = Scalp_SwingLookback;
   RT_CISDLookback     = Scalp_CISDLookback;
   RT_OBLookback       = Scalp_OBLookback;
   RT_FVGLookback      = Scalp_FVGLookback;
   RT_NEE_OBLookback   = Scalp_NEE_OBLookback;
   RT_NEE_FVGLookback  = Scalp_NEE_FVGLookback;
   RT_NEEPendingExpiry = Scalp_PendingExpiry;
   RT_SetupExpirySec   = Scalp_SetupExpirySec;
   RT_MSSRetestMode    = Scalp_MSSRetestMode;
   RT_MSSRetestBuffer  = Scalp_MSSRetestBuffer;
   RT_MSSFVGRadius     = Scalp_MSSFVGRadius;
   RT_PreferFVGatMSS   = Scalp_PreferFVGatMSS;

   Print("MMN: Scalp Mode ON — TradesCap:", RT_MaxTradesPerDay,
         " Cooldown:", RT_EntryCooldownSec, "s",
         " SwingLB:", RT_OTESwingLookback,
         " OB/FVG LB:", RT_OBLookback, "/", RT_FVGLookback,
         " NEE pending expiry:", RT_NEEPendingExpiry, " bars");

   if(StructureTF != PERIOD_M1 || ConfirmTF != PERIOD_M1 || ExecutionTF != PERIOD_M1)
      Print("MMN: NOTE — Scalp Mode is on but StructureTF/ConfirmTF/ExecutionTF are not all M1. ",
            "Set them to M1 in inputs for true M1 scalping; Scalp Mode only scales counts/limits, not the chart timeframe.");
}

string FormatSLDisplay()
{
   double p    = GetPoint();
   int    digs = (int)SymbolInfoInteger(ActiveSymbol, SYMBOL_DIGITS);

   if(InstrumentType == "Gold"   || InstrumentType == "Silver")
      return DoubleToString(RT_StopLossPoints * p, 2) + " USD/pt";

   if(InstrumentType == "GBPUSD" || InstrumentType == "Forex")
      return DoubleToString(RT_StopLossPoints / 10.0, 1) + " pips ("
           + IntegerToString((int)RT_StopLossPoints) + " pts)";

   if(InstrumentType == "NAS100" || InstrumentType == "SP500" || InstrumentType == "DOW")
      return DoubleToString(RT_StopLossPoints * p, 1) + " pts";

   return DoubleToString(RT_StopLossPoints * p, digs) + " pts";
}

int ToSrv(int sastH)
{
   int h = sastH + BrokerOffsetFromSAST;
   if(h<0) h+=24; if(h>=24) h-=24; return h;
}

// Converts a broker-server timestamp to its SAST-equivalent datetime,
// used for labelling alert messages with local (SAST) time.
datetime ToSAST(datetime brokerTime)
{
   return brokerTime - BrokerOffsetFromSAST * 3600;
}

//════════════════════════════════════════════════════════════════════
//  INIT / DEINIT
//════════════════════════════════════════════════════════════════════

int OnInit()
{
   ActiveSymbol   = GetActiveSymbol();
   InstrumentType = GetInstrumentType(ActiveSymbol);

   if(!SymbolSelect(ActiveSymbol, true)) {
      Alert("Market Makers Nightmare: Symbol '", ActiveSymbol, "' not found!");
      return INIT_FAILED;
   }

   // ── Apply instrument preset BEFORE fill mode detection ───────────
   // This sets all RT_ variables based on the detected symbol so the
   // rest of OnInit uses the correct instrument-specific values
   ApplyInstrumentPreset();
   ApplyScalpMode();
   RT_UseNEE = UseNewEntryEngine;   // startup default; live-toggled afterward via dashboard click

   // ── Filling mode: detect from the active symbol, not hardcoded ───
   // Must call AFTER ActiveSymbol is set so GetFillMode() reads the right symbol
   ENUM_ORDER_TYPE_FILLING detectedFill = GetFillMode();
   trade.SetExpertMagicNumber(MagicNumber);
   trade.SetDeviationInPoints(RT_MaxSlippagePoints);
   trade.SetTypeFilling(detectedFill);   // symbol-aware, not hardcoded IOC
   trade.SetAsyncMode(false);

   Print("Fill mode detected for ", ActiveSymbol, ": ", EnumToString(detectedFill));

   // ── State reset ─────────────────────────────────────────────────
   pending.active     = false;
   pendingZoneCount   = 0;
   ArrayResize(pendingZones, MaxPendingZones);
   currentOTE.valid   = false;

   mssState.bullMSS        = false;
   mssState.bearMSS        = false;
   mssState.bullBreakLevel = 0;
   mssState.bearBreakLevel = 0;
   mssState.bullTime       = 0;    // ← initialised explicitly
   mssState.bearTime       = 0;    // ← initialised explicitly

   cisdState.bullCISD  = false;
   cisdState.bearCISD  = false;
   cisdState.cisdHigh  = 0;
   cisdState.cisdLow   = 0;
   cisdState.cisdClose = 0;
   cisdState.cisdTime  = 0;
   cisdState.valid     = false;

   mmModel.buyModelActive  = false;
   mmModel.sellModelActive = false;
   mmModel.sweepLevel      = 0;
   mmModel.sweepTime       = 0;
   mmModel.valid           = false;

   pdZone.valid            = false;
   idmCount                = 0;
   ArrayResize(idmLevels, 0);

   // ── Judas Swing state reset ───────────────────────────────────────
   // Must be explicit: global structs retain their values across OnInit
   // calls (e.g. input change while running). The daily reset only clears
   // active/sweepSeen/confirmed — a full clean slate is needed here.
   judas.active         = false;
   judas.sweepSeen      = false;
   judas.confirmed      = false;
   judas.lastSignalDate = 0;
   judas.sweptHigh      = false;
   judas.sweepExtreme   = 0;
   judas.sweepTime      = 0;
   judas.bullish        = false;
   judas.confirmedTime  = 0;
   judas.confirmedPrice = 0;
   judas.windowStart    = 0;
   judas.barsWatched    = 0;
   judas.sessionName    = "";

   // ── NEW ENTRY ENGINE state reset ─────────────────────────────────
   NEE_Reset("OnInit");

   ArrayResize(managedTrades, 0);

   // ── Time globals — all set explicitly ───────────────────────────
   LastTradeDate       = 0;       // 0 = triggers daily reset on first tick (correct)
   LastEntryTime       = 0;
   AsiaRangeDate       = 0;
   LastAlertedMSSBull  = 0;
   LastAlertedMSSBear  = 0;
   LastAlertedCISDTime = 0;

   // ── Dashboard cache ──────────────────────────────────────────────
   ArrayResize(CachedRowVal, CacheSlots);
   ArrayResize(CachedRowClr, CacheSlots);
   for(int i=0; i<CacheSlots; i++) { CachedRowVal[i]="__UNINIT__"; CachedRowClr[i]=clrNONE; }
   DashboardDirty  = true;

   // Use GetTickCount64() so first timer fire doesn't get a giant ulong delta
   ulong nowMS     = GetTickCount64();
   LastDashDrawMS  = nowMS;
   LastTradeMgmtMS = nowMS;

   // Millisecond timer — uses smaller of both intervals
   EventSetMillisecondTimer(MathMin(DashRefreshMS, TradeManageMS));

   BuildLiquidityLevels();
   DrawLiquidityLines();
   DrawDashboard();

   Print("Market Makers Nightmare v3.42 | ", ActiveSymbol, " (", InstrumentType,
         ") | Fill:", EnumToString(detectedFill),
         " | OTE:", UseOTE, " | MSS:", UseMSS,
         " | DashMS:", DashRefreshMS);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   if(g_atrHandle != INVALID_HANDLE) { IndicatorRelease(g_atrHandle); g_atrHandle = INVALID_HANDLE; }
   ObjectsDeleteAll(0, PFX);
   ObjectsDeleteAll(0, LPFX);
   ObjectsDeleteAll(0, OPFX);
   ObjectsDeleteAll(0, MPFX);
   ObjectsDeleteAll(0, CPFX);
   ObjectsDeleteAll(0, PDPFX);
   ObjectsDeleteAll(0, IDMPFX);
   ObjectsDeleteAll(0, MMBPFX);
   ObjectsDeleteAll(0, ABPFX);
   ObjectsDeleteAll(0, NPFX);
   ObjectsDeleteAll(0, JPFX);
}

//════════════════════════════════════════════════════════════════════
//  ON TIMER — throttled dashboard + trade management
//  Runs at MathMin(DashRefreshMS, TradeManageMS) interval
//════════════════════════════════════════════════════════════════════

void OnChartEvent(const int id, const long &lparam,
                  const double &dparam, const string &sparam)
{
   if(id == CHARTEVENT_OBJECT_CLICK) {
      // Toggle dashboard minimize when title bar or button is clicked
      if(sparam == DASH_BTN || sparam == PFX+"T1" || sparam == PFX+"HDR") {
         DashMinimized  = !DashMinimized;
         DashboardDirty = true;
         // Force immediate redraw
         DrawDashboard();
      }
      // Toggle entry engine (NEE <-> Legacy) live when the Engine row is clicked
      else if(sparam == MODE_BTN+"_L" || sparam == MODE_BTN+"_V") {
         RT_UseNEE = !RT_UseNEE;
         string modeNow = RT_UseNEE ? "NEE" : "LEGACY";
         if(nee.active || pending.active)
            Print("Market Makers Nightmare: engine switched to ", modeNow,
                  " — the in-progress setup on the other engine is no longer being tracked.");
         else
            Print("Market Makers Nightmare: engine switched to ", modeNow, ".");
         DashboardDirty = true;
         // Force immediate redraw
         DrawDashboard();
      }
   }
}

void OnTimer()
{
   ulong nowMS = GetTickCount64();

   // Trade management — every TradeManageMS ms
   if(nowMS - LastTradeMgmtMS >= (ulong)TradeManageMS) {
      LastTradeMgmtMS = nowMS;
      ManageOpenTrades();
   }

   // Dashboard redraw — every DashRefreshMS ms AND only if dirty
   if(nowMS - LastDashDrawMS >= (ulong)DashRefreshMS) {
      if(!UseDirtyFlag || DashboardDirty) {
         LastDashDrawMS = nowMS;
         DashboardDirty = false;
         DrawDashboard();
      }
   }
}

//════════════════════════════════════════════════════════════════════
//  MAIN TICK — strategy logic only, no drawing
//════════════════════════════════════════════════════════════════════

void OnTick()
{
   // ── Structure bar (M15) ─────────────────────────────────────────
   static datetime lastStructBar = 0;
   datetime structBar = iTime(ActiveSymbol, StructureTF, 0);
   bool newStructBar  = (structBar != lastStructBar);
   if(newStructBar) lastStructBar = structBar;

   // ── Execution bar (M1) ──────────────────────────────────────────
   static datetime lastExecBar = 0;
   datetime execBar  = iTime(ActiveSymbol, ExecutionTF, 0);
   bool newExecBar   = (execBar != lastExecBar);
   if(newExecBar) lastExecBar = execBar;

   // ── Daily reset ─────────────────────────────────────────────────
   if(newStructBar) {
      // Integer division gives the floor of today's UTC day — fires exactly once per calendar day
      datetime today = (datetime)((TimeCurrent() / 86400) * 86400);
      if(today != LastTradeDate) {
         TradesToday       = 0;
         LastTradeDate     = today;
         // ── Protection: capture today's starting balance, reset daily P&L ─
         DailyStartBalance = AccountInfoDouble(ACCOUNT_BALANCE);
         DailyClosedPnL    = 0;
         if(ResumeNextDay && TradingHalted) {
            TradingHalted = false;
            HaltReason    = "";
            Print("MMN: Protection lifted — new trading day, trading resumed.");
         }
         pending.active    = false;
         pendingZoneCount  = 0;
         ArrayResize(pendingZones, MaxPendingZones);
         currentOTE.valid  = false;
         mssState.bullMSS  = false;
         mssState.bearMSS  = false;
         cisdState.bullCISD= false;
         cisdState.bearCISD= false;
         cisdState.valid   = false;
         MSSStatus = "---"; OTEStatus = "---"; CISDStatus = "---";
         ObjectsDeleteAll(0, OPFX);
         ObjectsDeleteAll(0, MPFX);
         ObjectsDeleteAll(0, CPFX);
         ObjectsDeleteAll(0, PDPFX);
         ObjectsDeleteAll(0, IDMPFX);
         ObjectsDeleteAll(0, MMBPFX);
         ObjectsDeleteAll(0, ABPFX);
         ObjectsDeleteAll(0, JPFX);
         judas.active         = false;
         judas.sweepSeen      = false;
         judas.confirmed      = false;
         judas.lastSignalDate = 0;   // clear so today's signal can display
         mmModel.buyModelActive  = false;
         mmModel.sellModelActive = false;
         mmModel.valid           = false;
         pdZone.valid            = false;
         idmCount                = 0;
         ArrayResize(idmLevels, 0);
         MMModelStatus = "---";
         PDStatus      = "---";
         IDMStatus     = "---";
         BuildLiquidityLevels();
         DrawLiquidityLines();
         NEE_Reset("Daily reset");
         DashboardDirty = true;
      }
   }

   if(TradesToday >= RT_MaxTradesPerDay) {
      if(ExecStatus != "Max trades reached") { ExecStatus = "Max trades reached"; DashboardDirty = true; }
      // NEE pending order monitoring still needs to run even when daily cap is hit,
      // so an already-placed limit order can still be tracked/expired/invalidated.
      if(RT_UseNEE) NEE_MonitorPendingOrder();
      return;
   }

   // Spread guard
   long spreadNow = GetSpread();
   if(spreadNow > RT_MaxSpreadPoints) {
      string newStatus = "Spread too wide: " + IntegerToString((int)spreadNow);
      if(ExecStatus != newStatus) { ExecStatus = newStatus; DashboardDirty = true; }
      if(RT_UseNEE) NEE_MonitorPendingOrder();
      return;
   }

   //═══════════════════════════════════════════════════════════════
   //  NEW ENTRY ENGINE — sequential Sweep→CISD→MSS→OTE→OB/FVG→Limit
   //═══════════════════════════════════════════════════════════════
   if(RT_UseNEE) {
      if(newStructBar) {
         BuildAsiaRange();
         DrawAsiaBox();
         DetectJudasSwing();
         DetectFVGs();
         DetectOrderBlocks();
         UpdateLiquiditySweeps();
         ComputePremiumDiscount();   // ← was missing: P/D never computed in NEE path
         ComputeOTE();               // ← kept for dashboard OTE display row
         DrawOTE();                  // ← draw OTE zone box/lines on chart
         DetectInducement();         // ← needed for MM model and IDM display
         DetectMMModel();            // ← needed for MM model dashboard row
         DetectMSS();
         DetectCISD();
         DrawMSS();
         DrawCISD();
         DrawPDZone();               // ← draw P/D lines on chart
         DrawIDMLevels();            // ← draw inducement lines
         DashboardDirty = true;

         bool inKZ_NEE = IsInKillZone();
         NEE_Step(inKZ_NEE);
      }
      // Pending order is monitored every tick — not just on M1 close — so a
      // fast retracement into the limit price is never missed between bars.
      NEE_MonitorPendingOrder();
      return;   // NEE owns this tick fully; legacy path does not also run
   }

   // ── M15 structure analysis on new bar — LEGACY PATH ─────────────
   if(newStructBar) {
      BuildAsiaRange();
      DetectFVGs();
      DetectOrderBlocks();
      UpdateLiquiditySweeps();
      ComputeOTE();
      DetectMSS();
      DetectCISD();
      ComputePremiumDiscount();
      DetectInducement();
      DetectMMModel();
      DrawOTE();
      DrawMSS();
      DrawCISD();
      DrawPDZone();
      DrawIDMLevels();
      DrawAsiaBox();
      DetectJudasSwing();
      DashboardDirty = true;

      if(!IsInKillZone()) { ExecStatus="Outside Kill Zone"; pending.active=false; return; }

      int htfBias = GetHTFBias();
      string biasReason;
      // Build a dummy direction from AMD+liquidity context to check alignment early
      // (full direction is set in BuildPendingSetup, so we check both possibilities
      //  and only block if NEITHER direction is aligned)
      bool buyAligned  = !RequireBiasAlignment || BiasAlignedForTrade(true,  biasReason);
      bool sellAligned = !RequireBiasAlignment || BiasAlignedForTrade(false, biasReason);
      if(!buyAligned && !sellAligned) {
         ExecStatus = biasReason;
         return;
      }

      int amd = GetAMDPhase();
      if(amd==0) { ExecStatus="Inside Asia range"; return; }

      BuildPendingSetup(htfBias, amd);
   }

   // ── M1/M5 zone entry scan — fires whenever price enters a registered zone ──
   if(newExecBar) {
      ScanZoneEntry();   // scan all registered zones for price entry

      // Legacy single-pending path (used when M5 confirmation is enabled)
      if(pending.active) {
         if(TimeCurrent() - pending.createdAt > RT_SetupExpirySec) {
            pending.active = false;
            ExecStatus     = "Setup expired";
            DashboardDirty = true;
         } else if(TimeCurrent() - LastEntryTime >= RT_EntryCooldownSec) {
            TryExecute();
            DashboardDirty = true;
         }
      }
   }
}

//════════════════════════════════════════════════════════════════════
//  OTE — OPTIMUM TRADE ENTRY
//  Finds most recent M15 swing, computes 62%-79% Fib retrace zone
//════════════════════════════════════════════════════════════════════

void ComputeOTE()
{
   currentOTE.valid = false;
   int htfBias = GetHTFBias();
   int bars = MathMin(RT_OTESwingLookback, iBars(ActiveSymbol, StructureTF)-1);
   if(bars < 4) return;

   if(htfBias > 0) {
      // BULLISH OTE: swing HIGH forms first (older, larger bar index),
      // then price sweeps DOWN taking out the swing LOW (recent, smaller bar index).
      // OTE = retrace back UP into the 70.5%-79% fib zone of the High->Low range.
      double swingLo = DBL_MAX; int loIdx = -1;
      for(int i=1; i<bars; i++) {
         double l = iLow(ActiveSymbol, StructureTF, i);
         if(l < swingLo) { swingLo=l; loIdx=i; }
      }
      // Swing HIGH preceded the swept low — search OLDER bars (larger index)
      double swingHi = -DBL_MAX;
      for(int i=loIdx+1; i<bars; i++) {
         double h = iHigh(ActiveSymbol, StructureTF, i);
         if(h > swingHi) { swingHi=h; }
      }
      if(loIdx<0 || swingHi <= -DBL_MAX/2.0 || swingHi<=swingLo) return;

      double range         = swingHi - swingLo;
      currentOTE.swingHigh = swingHi;
      currentOTE.swingLow  = swingLo;
      // Buy OTE: price retraces DOWN from swingHi.
      // ote705 (70.5% = FibLow) -> shallower retrace = HIGHER price
      // ote79  (79%   = FibHigh) -> deeper retrace   = LOWER price
      // Store lower price in ote705, higher in ote79, then normalise.
      currentOTE.ote705    = swingHi - range * OTE_FibLow;   // shallower = higher
      currentOTE.ote79     = swingHi - range * OTE_FibHigh;  // deeper    = lower
      if(currentOTE.ote705 > currentOTE.ote79) { double t=currentOTE.ote705; currentOTE.ote705=currentOTE.ote79; currentOTE.ote79=t; }
      currentOTE.bullish   = true;
      currentOTE.valid     = true;
      OTEStatus = StringFormat("BULL OTE 70.5%%–79%%  %.5f – %.5f", currentOTE.ote705, currentOTE.ote79);
   }
   else if(htfBias < 0) {
      // BEARISH OTE: swing LOW forms first (older, larger bar index),
      // then price sweeps UP taking out the swing HIGH (recent, smaller bar index).
      // OTE = retrace back DOWN into the 70.5%-79% fib zone of the Low->High range.
      double swingHi = -DBL_MAX; int hiIdx = -1;
      for(int i=1; i<bars; i++) {
         double h = iHigh(ActiveSymbol, StructureTF, i);
         if(h > swingHi) { swingHi=h; hiIdx=i; }
      }
      // Swing LOW preceded the swept high — search OLDER bars (larger index)
      double swingLo = DBL_MAX;
      for(int i=hiIdx+1; i<bars; i++) {
         double l = iLow(ActiveSymbol, StructureTF, i);
         if(l < swingLo) { swingLo=l; }
      }
      if(hiIdx<0 || swingLo>=DBL_MAX/2.0 || swingHi<=swingLo) return;

      double range         = swingHi - swingLo;
      currentOTE.swingHigh = swingHi;
      currentOTE.swingLow  = swingLo;
      // Sell OTE: price retraces UP from swingLo.
      currentOTE.ote705    = swingLo + range * OTE_FibLow;   // 70.5% up from low
      currentOTE.ote79     = swingLo + range * OTE_FibHigh;  // 79%   up from low
      if(currentOTE.ote705 > currentOTE.ote79) { double t=currentOTE.ote705; currentOTE.ote705=currentOTE.ote79; currentOTE.ote79=t; }
      currentOTE.bullish   = false;
      currentOTE.valid     = true;
      OTEStatus = StringFormat("BEAR OTE 70.5%%–79%%  %.5f – %.5f", currentOTE.ote705, currentOTE.ote79);
   }
   else {
      // Neutral H4 bias — no OTE computed.
      OTEStatus = "No HTF bias";
   }
}

bool PriceInOTE(bool isBuy)
{
   if(!UseOTE || !currentOTE.valid) return true;
   double price = isBuy ? GetAsk() : GetBid();
   if(isBuy  && currentOTE.bullish)  return price >= currentOTE.ote705 && price <= currentOTE.ote79;
   if(!isBuy && !currentOTE.bullish) return price >= currentOTE.ote705 && price <= currentOTE.ote79;
   return false;
}

void DrawOTE()
{
   ObjectsDeleteAll(0, OPFX);
   if(!DrawOTEZone || !currentOTE.valid) return;

   datetime t1 = iTime(ActiveSymbol, StructureTF, RT_OTESwingLookback);
   datetime t2 = iTime(ActiveSymbol, StructureTF, 0) + PeriodSeconds(StructureTF)*10;

   // Shaded OTE rectangle
   string nBox = OPFX+"BOX";
   if(ObjectFind(0,nBox)<0) ObjectCreate(0,nBox,OBJ_RECTANGLE,0,t1,currentOTE.ote705,t2,currentOTE.ote79);
   ObjectSetInteger(0,nBox,OBJPROP_COLOR,     ClrOTE);
   ObjectSetInteger(0,nBox,OBJPROP_STYLE,     STYLE_SOLID);
   ObjectSetInteger(0,nBox,OBJPROP_WIDTH,     1);
   ObjectSetInteger(0,nBox,OBJPROP_FILL,      true);
   ObjectSetInteger(0,nBox,OBJPROP_BACK,      true);
   ObjectSetInteger(0,nBox,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0, nBox, OBJPROP_TIME,  0, t1);              // anchor 1 time
   ObjectSetInteger(0, nBox, OBJPROP_TIME,  1, t2);              // anchor 2 time
   ObjectSetDouble(0,  nBox, OBJPROP_PRICE, 0, currentOTE.ote705); // anchor 1 price
   ObjectSetDouble(0,  nBox, OBJPROP_PRICE, 1, currentOTE.ote79); // anchor 2 price

   // 62% line
   string n62 = OPFX+"62";
   if(ObjectFind(0,n62)<0) ObjectCreate(0,n62,OBJ_HLINE,0,0,currentOTE.ote705);
   ObjectSetDouble(0,n62,  OBJPROP_PRICE, currentOTE.ote705);
   ObjectSetInteger(0,n62, OBJPROP_COLOR, ClrOTE);
   ObjectSetInteger(0,n62, OBJPROP_STYLE, STYLE_DOT);
   ObjectSetInteger(0,n62, OBJPROP_WIDTH, 1);
   ObjectSetString(0,n62,  OBJPROP_TEXT,  "OTE 70.5%");
   ObjectSetInteger(0,n62, OBJPROP_SELECTABLE, false);

   // 79% line
   string n79 = OPFX+"79";
   if(ObjectFind(0,n79)<0) ObjectCreate(0,n79,OBJ_HLINE,0,0,currentOTE.ote79);
   ObjectSetDouble(0,n79,  OBJPROP_PRICE, currentOTE.ote79);
   ObjectSetInteger(0,n79, OBJPROP_COLOR, ClrOTE);
   ObjectSetInteger(0,n79, OBJPROP_STYLE, STYLE_DOT);
   ObjectSetInteger(0,n79, OBJPROP_WIDTH, 1);
   ObjectSetString(0,n79,  OBJPROP_TEXT,  "OTE 79%");
   ObjectSetInteger(0,n79, OBJPROP_SELECTABLE, false);

   // Label
   string nLbl = OPFX+"LBL";
   if(ObjectFind(0,nLbl)<0) ObjectCreate(0,nLbl,OBJ_TEXT,0,t2,currentOTE.ote79);
   ObjectSetString(0,nLbl,  OBJPROP_TEXT,    currentOTE.bullish?"OTE BUY 70.5-79%":"OTE SELL 70.5-79%");
   ObjectSetInteger(0,nLbl, OBJPROP_COLOR,   ClrOTE);
   ObjectSetInteger(0,nLbl, OBJPROP_FONTSIZE,8);
   ObjectSetInteger(0,nLbl, OBJPROP_SELECTABLE, false);

   // Swing High line
   string nSH = OPFX+"SH";
   if(ObjectFind(0,nSH)<0) ObjectCreate(0,nSH,OBJ_HLINE,0,0,currentOTE.swingHigh);
   ObjectSetDouble(0,nSH,  OBJPROP_PRICE, currentOTE.swingHigh);
   ObjectSetInteger(0,nSH, OBJPROP_COLOR, C'80,80,120');
   ObjectSetInteger(0,nSH, OBJPROP_STYLE, STYLE_DOT);
   ObjectSetString(0,nSH,  OBJPROP_TEXT,  "Swing High");
   ObjectSetInteger(0,nSH, OBJPROP_SELECTABLE, false);

   // Swing Low line
   string nSL = OPFX+"SL";
   if(ObjectFind(0,nSL)<0) ObjectCreate(0,nSL,OBJ_HLINE,0,0,currentOTE.swingLow);
   ObjectSetDouble(0,nSL,  OBJPROP_PRICE, currentOTE.swingLow);
   ObjectSetInteger(0,nSL, OBJPROP_COLOR, C'80,80,120');
   ObjectSetInteger(0,nSL, OBJPROP_STYLE, STYLE_DOT);
   ObjectSetString(0,nSL,  OBJPROP_TEXT,  "Swing Low");
   ObjectSetInteger(0,nSL, OBJPROP_SELECTABLE, false);

   ChartRedraw();
}

//════════════════════════════════════════════════════════════════════
//  BIAS HELPERS — used by CISD / MSS alert & journal enrichment
//════════════════════════════════════════════════════════════════════

// Returns a compact one-line summary of H4 and 1D bias for printing.
// Example: "H4: ▲ BULL  |  1D: ▼ BEAR"
string BiasString(int h4, int d1)
{
   string h4Str = (h4 == 1) ? "▲ BULL" : (h4 == -1) ? "▼ BEAR" : "— NEUT";
   string d1Str = (d1 == 1) ? "▲ BULL" : (d1 == -1) ? "▼ BEAR" : "— FLAT";
   return "H4: " + h4Str + "  |  1D: " + d1Str;
}

// Returns a compact alignment tag for the dashboard CISDStatus row.
// Example: "✔ ALIGNED", "◆ PARTIAL", "✘ COUNTER", "— NEUTRAL"
string BiasAlignTag(bool isBull, int h4, int d1)
{
   int dir = isBull ? 1 : -1;
   bool h4M = (h4 == dir);
   bool d1M = (d1 == dir);
   if(h4M && d1M)            return "✔ ALIGNED";
   if(h4M || d1M)            return "◆ PARTIAL";
   if(h4 == 0 && d1 == 0)   return "— NEUTRAL";
   return "✘ COUNTER";
}

// Returns a full plain-text assessment sentence for alerts and journal.
string CISDAssessment(bool isBull, int h4, int d1)
{
   int dir = isBull ? 1 : -1;
   bool h4M = (h4 == dir);
   bool d1M = (d1 == dir);
   if(h4M && d1M)
      return "ALIGNED ✔  H4 + 1D both confirm direction — high-probability setup";
   if(h4M)
      return "PARTIAL ◆  H4 confirms, 1D neutral/opposing — manage size accordingly";
   if(d1M)
      return "PARTIAL ◆  1D confirms, H4 neutral/opposing — manage size accordingly";
   if(h4 == 0 && d1 == 0)
      return "NEUTRAL —  No HTF bias detected in either direction — lower conviction";
   // At least one bias opposes and neither matches — classify as counter-trend
   if(h4 == 0)
      return "COUNTER ✘  CISD against 1D bias with no H4 context — proceed with caution";
   if(d1 == 0)
      return "COUNTER ✘  CISD against H4 bias with no 1D context — proceed with caution";
   return "COUNTER ✘  CISD opposes both H4 and 1D bias — counter-trend, high risk";
}

// Same assessment sentence tailored for MSS context.
string MSSAssessment(bool isBull, int h4, int d1)
{
   int dir = isBull ? 1 : -1;
   bool h4M = (h4 == dir);
   bool d1M = (d1 == dir);
   if(h4M && d1M)
      return "ALIGNED ✔  H4 + 1D confirm MSS — strong follow-through expected";
   if(h4M)
      return "PARTIAL ◆  H4 confirms MSS, 1D neutral/opposing — trade with caution";
   if(d1M)
      return "PARTIAL ◆  1D confirms MSS, H4 neutral/opposing — trade with caution";
   if(h4 == 0 && d1 == 0)
      return "NEUTRAL —  MSS with no HTF bias context — lower conviction";
   if(h4 == 0)
      return "COUNTER ✘  MSS against 1D bias with no H4 context — proceed with caution";
   if(d1 == 0)
      return "COUNTER ✘  MSS against H4 bias with no 1D context — proceed with caution";
   return "COUNTER ✘  MSS against H4 + 1D bias — likely a trap, avoid or reduce size";
}

// ── Bias alignment gate ───────────────────────────────────────────
// Returns true if the trade direction is permitted by H4 + Daily bias.
// Called by both the legacy path and NEE path before placing any order.
// isBuy=true → need bullish bias; isBuy=false → need bearish bias.
bool BiasAlignedForTrade(bool isBuy, string &reason)
{
   if(!RequireBiasAlignment) return true;   // filter disabled — allow all

   int h4  = GetHTFBias();
   int d1  = GetDailyBias();
   int dir = isBuy ? 1 : -1;

   // Each bias is OK when it matches direction, or when neutral is allowed
   bool h4OK = (h4 == dir) || (AllowNeutralBias && h4 == 0);
   bool d1OK = (d1 == dir) || (AllowNeutralBias && d1 == 0);

   if(h4OK && d1OK) return true;

   // Build a specific reason so the dashboard / journal shows exactly what failed
   string h4Str = (h4 ==  1) ? "▲ H4 BULL" : (h4 == -1) ? "▼ H4 BEAR" : "— H4 NEUT";
   string d1Str = (d1 ==  1) ? "▲ 1D BULL" : (d1 == -1) ? "▼ 1D BEAR" : "— 1D FLAT";
   string want  = isBuy ? "BUY needs BULL" : "SELL needs BEAR";

   if(!h4OK && !d1OK)
      reason = StringFormat("Bias blocked: %s + %s [%s]", h4Str, d1Str, want);
   else if(!h4OK)
      reason = StringFormat("Bias blocked: %s opposes [%s]  (1D ok)", h4Str, want);
   else
      reason = StringFormat("Bias blocked: %s opposes [%s]  (H4 ok)", d1Str, want);

   return false;
}

//════════════════════════════════════════════════════════════════════
//  ALERT ENGINE
//════════════════════════════════════════════════════════════════════

void FireAlert(string title, string message, string soundFile)
{
   // Kill zone filter — only alert if inside KZ (optional)
   if(AlertOnlyInKillZone && !IsInKillZone()) return;

   LastAlertText = title + " | " + TimeToString(TimeCurrent(), TIME_MINUTES);

   // Popup alert dialog in MT5
   if(AlertPopup)
      Alert(title + "\n" + message);

   // Push notification to MT5 mobile app
   // Requires: Tools → Options → Notifications → enable push
   if(AlertPush)
      SendNotification(title + " | " + message);

   // Email alert
   // Requires: Tools → Options → Email → configure SMTP
   if(AlertEmail)
      SendMail(title + " — MMN EA v3.42", message);

   // Sound alert
   if(AlertSound && StringLen(soundFile) > 0)
      PlaySound(soundFile);

   Print("ALERT: ", title, " | ", message);
}

void FireMSSAlert(bool isBull, double level)
{
   int    h4  = GetHTFBias();
   int    d1  = GetDailyBias();
   string dir     = isBull ? "BULLISH ▲" : "BEARISH ▼";
   string dirShort= isBull ? "▲ BULL"    : "▼ BEAR";
   string sound   = isBull ? SoundMSS_Bull : SoundMSS_Bear;
   string title   = "MMN MSS " + dirShort + " — " + ActiveSymbol;
   string msg     = StringFormat(
      "Market Structure Shift CONFIRMED\n"
      "Direction  : %s MSS\n"
      "Break Level: %s\n"
      "Symbol     : %s\n"
      "Time       : %s SAST\n"
      "──────────────────────────\n"
      "H4 Bias    : %s\n"
      "1D Bias    : %s\n"
      "Assessment : %s\n"
      "──────────────────────────\n"
      "Next step  : Watch for OTE zone + FVG/OB confluence.",
      dir,
      DoubleToString(level,(int)SymbolInfoInteger(ActiveSymbol,SYMBOL_DIGITS)),
      ActiveSymbol,
      TimeToString(ToSAST(TimeCurrent()), TIME_DATE|TIME_MINUTES),
      (h4 == 1) ? "▲ BULLISH" : (h4 == -1) ? "▼ BEARISH" : "— NEUTRAL",
      (d1 == 1) ? "▲ BULLISH" : (d1 == -1) ? "▼ BEARISH" : "— FLAT",
      MSSAssessment(isBull, h4, d1)
   );
   FireAlert(title, msg, sound);
}

void FireCISDAlert(bool isBull, double closePrice, datetime candleTime)
{
   string dir     = isBull ? "BULLISH ▲" : "BEARISH ▼";
   string dirShort= isBull ? "▲ BULL"    : "▼ BEAR";
   string sound   = isBull ? SoundCISD_Bull : SoundCISD_Bear;
   int    h4  = GetHTFBias();
   int    d1  = GetDailyBias();
   string title   = "MMN CISD " + dirShort + " — " + ActiveSymbol;
   string msg     = StringFormat(
      "Change In State of Delivery CONFIRMED\n"
      "Direction  : %s delivery\n"
      "Close Price: %s\n"
      "Symbol     : %s\n"
      "Candle Time: %s SAST\n"
      "──────────────────────────\n"
      "H4 Bias    : %s\n"
      "1D Bias    : %s\n"
      "Assessment : %s\n"
      "──────────────────────────\n"
      "Next step  : Await MSS confirmation, then target OTE zone.",
      dir,
      DoubleToString(closePrice,(int)SymbolInfoInteger(ActiveSymbol,SYMBOL_DIGITS)),
      ActiveSymbol,
      TimeToString(ToSAST(candleTime), TIME_DATE|TIME_MINUTES),
      (h4 == 1) ? "▲ BULLISH" : (h4 == -1) ? "▼ BEARISH" : "— NEUTRAL",
      (d1 == 1) ? "▲ BULLISH" : (d1 == -1) ? "▼ BEARISH" : "— FLAT",
      CISDAssessment(isBull, h4, d1)
   );
   FireAlert(title, msg, sound);
}

//════════════════════════════════════════════════════════════════════
//  MSS — MARKET STRUCTURE SHIFT
//  Detects a candle closing beyond the most recent M15 swing point
//  after a liquidity raid — confirms Change of Character (ChoCH)
//════════════════════════════════════════════════════════════════════

void DetectMSS()
{
   // Expire stale MSS
   datetime cutoff = iTime(ActiveSymbol, StructureTF, MSS_SwingLookback);
   if(mssState.bullMSS && mssState.bullTime < cutoff) mssState.bullMSS = false;
   if(mssState.bearMSS && mssState.bearTime < cutoff) mssState.bearMSS = false;

   double pt       = GetPoint();
   double minBreak = RT_MSS_MinBreakPoints * pt;
   int    bars     = MathMin(MSS_SwingLookback, iBars(ActiveSymbol, StructureTF)-2);

   // Find most recent M15 swing HIGH (needed for bullish MSS — price breaks above it)
   double swingHi = -DBL_MAX;
   for(int i=2; i<bars; i++) {
      double h = iHigh(ActiveSymbol, StructureTF, i);
      bool isSwingHi = h > iHigh(ActiveSymbol,StructureTF,i+1) &&
                       h > iHigh(ActiveSymbol,StructureTF,i-1);
      if(isSwingHi && h > swingHi) {
         swingHi  = h;
      }
   }

   // Find most recent M15 swing LOW (needed for bearish MSS — price breaks below it)
   double swingLo = DBL_MAX;
   for(int i=2; i<bars; i++) {
      double l = iLow(ActiveSymbol, StructureTF, i);
      bool isSwingLo = l < iLow(ActiveSymbol,StructureTF,i+1) &&
                       l < iLow(ActiveSymbol,StructureTF,i-1);
      if(isSwingLo && l < swingLo) {
         swingLo  = l;
      }
   }

   double lastClose = iClose(ActiveSymbol, StructureTF, 1);
   datetime lastT   = iTime(ActiveSymbol,  StructureTF, 1);

   // BULLISH MSS: close above swing high → change of character, expect buy
   if(swingHi > 0 && lastClose > swingHi + minBreak) {
      if(!mssState.bullMSS || mssState.bullBreakLevel != swingHi) {
         mssState.bullMSS        = true;
         mssState.bullBreakLevel = swingHi;
         mssState.bullTime       = lastT;
         MSSStatus = StringFormat("▲ BULL MSS @ %.5f", swingHi);
         Print("BULL MSS — broke ", swingHi, " @ ", TimeToString(lastT));

         // Fire alert only if this is a new level (deduplicated)
         if(AlertRepeat || LastAlertedMSSBull != swingHi) {
            LastAlertedMSSBull = swingHi;
            FireMSSAlert(true, swingHi);
         }
      }
   }

   // BEARISH MSS: close below swing low → change of character, expect sell
   if(swingLo < DBL_MAX && lastClose < swingLo - minBreak) {
      if(!mssState.bearMSS || mssState.bearBreakLevel != swingLo) {
         mssState.bearMSS        = true;
         mssState.bearBreakLevel = swingLo;
         mssState.bearTime       = lastT;
         MSSStatus = StringFormat("▼ BEAR MSS @ %.5f", swingLo);
         Print("BEAR MSS — broke ", swingLo, " @ ", TimeToString(lastT));

         // Fire alert only if this is a new level (deduplicated)
         if(AlertRepeat || LastAlertedMSSBear != swingLo) {
            LastAlertedMSSBear = swingLo;
            FireMSSAlert(false, swingLo);
         }
      }
   }

   if(!mssState.bullMSS && !mssState.bearMSS) MSSStatus = "No MSS yet";
}

bool MSSConfirmed(bool isBuy)
{
   if(!UseMSS) return true;
   return isBuy ? mssState.bullMSS : mssState.bearMSS;
}

void DrawMSS()
{
   ObjectsDeleteAll(0, MPFX);
   if(!DrawMSSLine) return;

   if(mssState.bullMSS) {
      string n = MPFX+"BULL";
      if(ObjectFind(0,n)<0) ObjectCreate(0,n,OBJ_HLINE,0,0,mssState.bullBreakLevel);
      ObjectSetDouble(0,n,  OBJPROP_PRICE,       mssState.bullBreakLevel);
      ObjectSetInteger(0,n, OBJPROP_COLOR,       ClrMSSBull);
      ObjectSetInteger(0,n, OBJPROP_STYLE,       STYLE_SOLID);
      ObjectSetInteger(0,n, OBJPROP_WIDTH,       2);
      ObjectSetString(0,n,  OBJPROP_TEXT,        "▲ MSS Bull Break");
      ObjectSetInteger(0,n, OBJPROP_SELECTABLE,  false);

      // Arrow label at break time
      string na = MPFX+"BULL_ARR";
      if(ObjectFind(0,na)<0) ObjectCreate(0,na,OBJ_ARROW_UP,0,mssState.bullTime,mssState.bullBreakLevel);
      ObjectSetInteger(0,na, OBJPROP_COLOR,      ClrMSSBull);
      ObjectSetInteger(0,na, OBJPROP_WIDTH,      2);
      ObjectSetInteger(0,na, OBJPROP_SELECTABLE, false);
   }

   if(mssState.bearMSS) {
      string n = MPFX+"BEAR";
      if(ObjectFind(0,n)<0) ObjectCreate(0,n,OBJ_HLINE,0,0,mssState.bearBreakLevel);
      ObjectSetDouble(0,n,  OBJPROP_PRICE,       mssState.bearBreakLevel);
      ObjectSetInteger(0,n, OBJPROP_COLOR,       ClrMSSBear);
      ObjectSetInteger(0,n, OBJPROP_STYLE,       STYLE_SOLID);
      ObjectSetInteger(0,n, OBJPROP_WIDTH,       2);
      ObjectSetString(0,n,  OBJPROP_TEXT,        "▼ MSS Bear Break");
      ObjectSetInteger(0,n, OBJPROP_SELECTABLE,  false);

      string na = MPFX+"BEAR_ARR";
      if(ObjectFind(0,na)<0) ObjectCreate(0,na,OBJ_ARROW_DOWN,0,mssState.bearTime,mssState.bearBreakLevel);
      ObjectSetInteger(0,na, OBJPROP_COLOR,      ClrMSSBear);
      ObjectSetInteger(0,na, OBJPROP_WIDTH,      2);
      ObjectSetInteger(0,na, OBJPROP_SELECTABLE, false);
   }

   ChartRedraw();
}

//════════════════════════════════════════════════════════════════════
//  CISD — CHANGE IN STATE OF DELIVERY
//
//  ICT concept: price was in a bearish delivery (series of lower
//  closes, down candles). A CISD occurs when a bullish candle
//  closes ABOVE the high of the prior bearish candle — the market
//  has switched its delivery from bearish to bullish.
//
//  This is the EARLIEST signal in the ICT sequence:
//    CISD → MSS → OTE → FVG/OB → entry
//
//  Bullish CISD: prior candle bearish (close < open),
//               current candle bullish AND closes above prior HIGH
//  Bearish CISD: prior candle bullish (close > open),
//               current candle bearish AND closes below prior LOW
//════════════════════════════════════════════════════════════════════

void DetectCISD()
{
   cisdState.valid = false;
   double pt      = GetPoint();
   double minBody = (CISD_MinBodyPct / 100.0);
   int    bars    = MathMin(RT_CISDLookback + 2, iBars(ActiveSymbol, StructureTF) - 1);

   // Scan from most recent bar backwards
   for(int i = 1; i < bars; i++) {
      double prevO = iOpen(ActiveSymbol,  StructureTF, i+1);
      double prevC = iClose(ActiveSymbol, StructureTF, i+1);
      double prevH = iHigh(ActiveSymbol,  StructureTF, i+1);
      double prevL = iLow(ActiveSymbol,   StructureTF, i+1);

      double curO  = iOpen(ActiveSymbol,  StructureTF, i);
      double curC  = iClose(ActiveSymbol, StructureTF, i);
      double curH  = iHigh(ActiveSymbol,  StructureTF, i);
      double curL  = iLow(ActiveSymbol,   StructureTF, i);

      double prevRange = prevH - prevL;
      double curRange  = curH  - curL;

      // Body size filter
      double prevBody  = MathAbs(prevC - prevO);
      double curBody   = MathAbs(curC  - curO);
      if(prevRange <= 0 || curRange <= 0) continue;
      if(prevBody / prevRange < minBody)  continue;
      if(curBody  / curRange  < minBody)  continue;

      bool prevBear = prevC < prevO;
      bool prevBull = prevC > prevO;
      bool curBull  = curC  > curO;
      bool curBear  = curC  < curO;

      // ── BULLISH CISD ─────────────────────────────────────────────
      // Prior candle was bearish → current candle closes above prior HIGH
      if(prevBear && curBull && curC > prevH) {
         if(CISDRequiresMSS && !mssState.bullMSS) continue;

         datetime cTime = iTime(ActiveSymbol, StructureTF, i);
         cisdState.bullCISD  = true;
         cisdState.bearCISD  = false;
         cisdState.cisdHigh  = curH;
         cisdState.cisdLow   = curL;
         cisdState.cisdClose = curC;
         cisdState.cisdTime  = cTime;
         cisdState.valid     = true;
         int h4B = GetHTFBias();
         int d1B = GetDailyBias();
         CISDStatus = StringFormat("▲ BULL CISD @ %.5f  [%s]", curC, BiasAlignTag(true, h4B, d1B));
         Print("BULL CISD — delivery shifted bullish @ bar ", i,
               " | time: ", TimeToString(cTime),
               " | ", BiasString(h4B, d1B),
               " | ", CISDAssessment(true, h4B, d1B));

         // Fire alert only if this candle is new (deduplicated)
         if(AlertRepeat || LastAlertedCISDTime != cTime) {
            LastAlertedCISDTime = cTime;
            FireCISDAlert(true, curC, cTime);
         }
         return;
      }

      // ── BEARISH CISD ─────────────────────────────────────────────
      // Prior candle was bullish → current candle closes below prior LOW
      if(prevBull && curBear && curC < prevL) {
         if(CISDRequiresMSS && !mssState.bearMSS) continue;

         datetime cTime = iTime(ActiveSymbol, StructureTF, i);
         cisdState.bearCISD  = true;
         cisdState.bullCISD  = false;
         cisdState.cisdHigh  = curH;
         cisdState.cisdLow   = curL;
         cisdState.cisdClose = curC;
         cisdState.cisdTime  = cTime;
         cisdState.valid     = true;
         int h4Bs = GetHTFBias();
         int d1Bs = GetDailyBias();
         CISDStatus = StringFormat("▼ BEAR CISD @ %.5f  [%s]", curC, BiasAlignTag(false, h4Bs, d1Bs));
         Print("BEAR CISD — delivery shifted bearish @ bar ", i,
               " | time: ", TimeToString(cTime),
               " | ", BiasString(h4Bs, d1Bs),
               " | ", CISDAssessment(false, h4Bs, d1Bs));

         // Fire alert only if this candle is new (deduplicated)
         if(AlertRepeat || LastAlertedCISDTime != cTime) {
            LastAlertedCISDTime = cTime;
            FireCISDAlert(false, curC, cTime);
         }
         return;
      }
   }

   if(!cisdState.valid) CISDStatus = "No CISD";
}

bool CISDConfirmed(bool isBuy)
{
   if(!UseCISD) return true;   // disabled = always pass
   if(!cisdState.valid) return false;
   return isBuy ? cisdState.bullCISD : cisdState.bearCISD;
}

void DrawCISD()
{
   ObjectsDeleteAll(0, CPFX);
   if(!DrawCISDArrow || !cisdState.valid) return;

   if(cisdState.bullCISD) {
      // Up arrow below the CISD candle
      string na = CPFX+"BULL_ARR";
      if(ObjectFind(0,na)<0) ObjectCreate(0,na,OBJ_ARROW_UP,0,cisdState.cisdTime,cisdState.cisdLow);
      ObjectSetDouble(0,na,  OBJPROP_PRICE,      cisdState.cisdLow - 5.0*GetPoint());
      ObjectSetInteger(0,na, OBJPROP_COLOR,      ClrCISDBull);
      ObjectSetInteger(0,na, OBJPROP_WIDTH,       3);
      ObjectSetInteger(0,na, OBJPROP_SELECTABLE, false);

      // Horizontal line at CISD close level
      string nl = CPFX+"BULL_LVL";
      if(ObjectFind(0,nl)<0) ObjectCreate(0,nl,OBJ_HLINE,0,0,cisdState.cisdClose);
      ObjectSetDouble(0,nl,  OBJPROP_PRICE,      cisdState.cisdClose);
      ObjectSetInteger(0,nl, OBJPROP_COLOR,      ClrCISDBull);
      ObjectSetInteger(0,nl, OBJPROP_STYLE,      STYLE_DASHDOTDOT);
      ObjectSetInteger(0,nl, OBJPROP_WIDTH,       1);
      ObjectSetString(0,nl,  OBJPROP_TEXT,       "CISD Bull Close");
      ObjectSetInteger(0,nl, OBJPROP_SELECTABLE, false);

      // Label text on chart
      string nlt = CPFX+"BULL_LBL";
      if(ObjectFind(0,nlt)<0) ObjectCreate(0,nlt,OBJ_TEXT,0,cisdState.cisdTime,cisdState.cisdHigh);
      ObjectSetString(0,nlt,  OBJPROP_TEXT,     "CISD ▲");
      ObjectSetInteger(0,nlt, OBJPROP_COLOR,    ClrCISDBull);
      ObjectSetInteger(0,nlt, OBJPROP_FONTSIZE, 8);
      ObjectSetInteger(0,nlt, OBJPROP_SELECTABLE, false);
   }

   if(cisdState.bearCISD) {
      // Down arrow above the CISD candle
      string na = CPFX+"BEAR_ARR";
      if(ObjectFind(0,na)<0) ObjectCreate(0,na,OBJ_ARROW_DOWN,0,cisdState.cisdTime,cisdState.cisdHigh);
      ObjectSetDouble(0,na,  OBJPROP_PRICE,      cisdState.cisdHigh + 5.0*GetPoint());
      ObjectSetInteger(0,na, OBJPROP_COLOR,      ClrCISDBear);
      ObjectSetInteger(0,na, OBJPROP_WIDTH,       3);
      ObjectSetInteger(0,na, OBJPROP_SELECTABLE, false);

      // Horizontal line at CISD close level
      string nl = CPFX+"BEAR_LVL";
      if(ObjectFind(0,nl)<0) ObjectCreate(0,nl,OBJ_HLINE,0,0,cisdState.cisdClose);
      ObjectSetDouble(0,nl,  OBJPROP_PRICE,      cisdState.cisdClose);
      ObjectSetInteger(0,nl, OBJPROP_COLOR,      ClrCISDBear);
      ObjectSetInteger(0,nl, OBJPROP_STYLE,      STYLE_DASHDOTDOT);
      ObjectSetInteger(0,nl, OBJPROP_WIDTH,       1);
      ObjectSetString(0,nl,  OBJPROP_TEXT,       "CISD Bear Close");
      ObjectSetInteger(0,nl, OBJPROP_SELECTABLE, false);

      // Label
      string nlt = CPFX+"BEAR_LBL";
      if(ObjectFind(0,nlt)<0) ObjectCreate(0,nlt,OBJ_TEXT,0,cisdState.cisdTime,cisdState.cisdLow);
      ObjectSetString(0,nlt,  OBJPROP_TEXT,     "CISD ▼");
      ObjectSetInteger(0,nlt, OBJPROP_COLOR,    ClrCISDBear);
      ObjectSetInteger(0,nlt, OBJPROP_FONTSIZE, 8);
      ObjectSetInteger(0,nlt, OBJPROP_SELECTABLE, false);
   }

   ChartRedraw();
}

//════════════════════════════════════════════════════════════════════
//  PREMIUM / DISCOUNT ENGINE
//  Reference range = recent swing high → swing low on M15
//  Equilibrium (EQ) = 50% — buy discount, sell premium
//════════════════════════════════════════════════════════════════════

void ComputePremiumDiscount()
{
   pdZone.valid = false;
   int bars = MathMin(RT_OTESwingLookback, iBars(ActiveSymbol, StructureTF)-1);
   if(bars < 4) return;

   // Find most recent significant swing high and low
   double swHi = -DBL_MAX, swLo = DBL_MAX;
   for(int i = 1; i < bars; i++) {
      double h = iHigh(ActiveSymbol, StructureTF, i);
      double l = iLow(ActiveSymbol,  StructureTF, i);
      if(h > swHi) swHi = h;
      if(l < swLo) swLo = l;
   }
   if(swHi <= swLo) return;

   double range = swHi - swLo;
   pdZone.rangeHigh    = swHi;
   pdZone.rangeLow     = swLo;
   pdZone.equilibrium  = swLo + range * 0.50;
   pdZone.premiumLow   = pdZone.equilibrium;   // premium: above EQ
   pdZone.premiumHigh  = swHi;
   pdZone.discountLow  = swLo;
   pdZone.discountHigh = pdZone.equilibrium;   // discount: below EQ
   pdZone.valid        = true;

   double price = iClose(ActiveSymbol, StructureTF, 0);
   if(price >= pdZone.premiumLow)
      PDStatus = StringFormat("▲ PREMIUM  EQ: %.5f", pdZone.equilibrium);
   else
      PDStatus = StringFormat("▼ DISCOUNT  EQ: %.5f", pdZone.equilibrium);
}

bool IsInDiscount(double price)
{
   if(!UsePremiumDiscount || !pdZone.valid) return true;  // no filter = always pass
   return (price <= pdZone.discountHigh);
}

bool IsInPremium(double price)
{
   if(!UsePremiumDiscount || !pdZone.valid) return true;
   return (price >= pdZone.premiumLow);
}

void DrawPDZone()
{
   ObjectsDeleteAll(0, PDPFX);
   if(!DrawPDLines || !pdZone.valid) return;

   datetime t1 = iTime(ActiveSymbol, StructureTF, RT_OTESwingLookback);
   datetime t2 = iTime(ActiveSymbol, StructureTF, 0) + PeriodSeconds(StructureTF) * 20;

   // Equilibrium line
   string nEQ = PDPFX+"EQ";
   if(ObjectFind(0,nEQ)<0) ObjectCreate(0,nEQ,OBJ_HLINE,0,0,pdZone.equilibrium);
   ObjectSetDouble(0,nEQ,  OBJPROP_PRICE, pdZone.equilibrium);
   ObjectSetInteger(0,nEQ, OBJPROP_COLOR, ClrEquilibrium);
   ObjectSetInteger(0,nEQ, OBJPROP_STYLE, STYLE_DASHDOTDOT);
   ObjectSetInteger(0,nEQ, OBJPROP_WIDTH, 1);
   ObjectSetString(0,nEQ,  OBJPROP_TEXT,  "EQ 50%");
   ObjectSetInteger(0,nEQ, OBJPROP_SELECTABLE, false);

   // Discount zone box (below EQ)
   string nDsc = PDPFX+"DISC";
   if(ObjectFind(0,nDsc)<0) ObjectCreate(0,nDsc,OBJ_RECTANGLE,0,t1,pdZone.discountLow,t2,pdZone.discountHigh);
   ObjectSetInteger(0,nDsc, OBJPROP_TIME,  0, t1);
   ObjectSetInteger(0,nDsc, OBJPROP_TIME,  1, t2);
   ObjectSetDouble(0,nDsc,  OBJPROP_PRICE, 0, pdZone.discountLow);
   ObjectSetDouble(0,nDsc,  OBJPROP_PRICE, 1, pdZone.discountHigh);
   ObjectSetInteger(0,nDsc, OBJPROP_COLOR, ClrDiscount);
   ObjectSetInteger(0,nDsc, OBJPROP_STYLE, STYLE_SOLID);
   ObjectSetInteger(0,nDsc, OBJPROP_FILL,  true);
   ObjectSetInteger(0,nDsc, OBJPROP_BACK,  true);
   ObjectSetInteger(0,nDsc, OBJPROP_SELECTABLE, false);

   // Premium zone box (above EQ)
   string nPrm = PDPFX+"PREM";
   if(ObjectFind(0,nPrm)<0) ObjectCreate(0,nPrm,OBJ_RECTANGLE,0,t1,pdZone.premiumLow,t2,pdZone.premiumHigh);
   ObjectSetInteger(0,nPrm, OBJPROP_TIME,  0, t1);
   ObjectSetInteger(0,nPrm, OBJPROP_TIME,  1, t2);
   ObjectSetDouble(0,nPrm,  OBJPROP_PRICE, 0, pdZone.premiumLow);
   ObjectSetDouble(0,nPrm,  OBJPROP_PRICE, 1, pdZone.premiumHigh);
   ObjectSetInteger(0,nPrm, OBJPROP_COLOR, ClrPremium);
   ObjectSetInteger(0,nPrm, OBJPROP_STYLE, STYLE_SOLID);
   ObjectSetInteger(0,nPrm, OBJPROP_FILL,  true);
   ObjectSetInteger(0,nPrm, OBJPROP_BACK,  true);
   ObjectSetInteger(0,nPrm, OBJPROP_SELECTABLE, false);

   ChartRedraw();
}

//════════════════════════════════════════════════════════════════════
//  INDUCEMENT DETECTION
//  Equal highs or equal lows formed on H1 that price raids first
//  After inducement is swept, expect the real directional move
//════════════════════════════════════════════════════════════════════

void DetectInducement()
{
   ArrayResize(idmLevels, 0);
   idmCount = 0;
   if(!UseInducement) return;

   double pt  = GetPoint();
   double tol = IDM_Tolerance * pt;
   int    bars = MathMin(IDM_Lookback, iBars(ActiveSymbol, PERIOD_H1) - 2);

   double prevHi = iHigh(ActiveSymbol, PERIOD_H1, bars);
   double prevLo = iLow(ActiveSymbol,  PERIOD_H1, bars);

   // Walk forward looking for equal highs / equal lows
   for(int i = bars - 1; i >= 1; i--) {
      double h = iHigh(ActiveSymbol, PERIOD_H1, i);
      double l = iLow(ActiveSymbol,  PERIOD_H1, i);

      // Equal high — price failed to break above → buyside inducement
      if(MathAbs(h - prevHi) <= tol && h > prevLo) {
         int sz = ArraySize(idmLevels);
         ArrayResize(idmLevels, sz+1);
         idmLevels[sz].price   = (h + prevHi) / 2.0;
         idmLevels[sz].buyside = true;
         idmLevels[sz].swept   = iHigh(ActiveSymbol, PERIOD_H1, 0) > idmLevels[sz].price + tol;
         idmLevels[sz].formed  = iTime(ActiveSymbol, PERIOD_H1, i);
         idmCount++;
      }
      // Equal low — price failed to break below → sellside inducement
      if(MathAbs(l - prevLo) <= tol && l < prevHi) {
         int sz = ArraySize(idmLevels);
         ArrayResize(idmLevels, sz+1);
         idmLevels[sz].price   = (l + prevLo) / 2.0;
         idmLevels[sz].buyside = false;
         idmLevels[sz].swept   = iLow(ActiveSymbol, PERIOD_H1, 0) < idmLevels[sz].price - tol;
         idmLevels[sz].formed  = iTime(ActiveSymbol, PERIOD_H1, i);
         idmCount++;
      }

      prevHi = h;
      prevLo = l;
   }

   // Update sweep status against latest M15 bar
   double lastH = iHigh(ActiveSymbol, StructureTF, 1);
   double lastL = iLow(ActiveSymbol,  StructureTF, 1);
   int sweptBuy = 0, sweptSell = 0;
   for(int i = 0; i < idmCount; i++) {
      if(idmLevels[i].buyside  && lastH > idmLevels[i].price) { idmLevels[i].swept = true; sweptBuy++;  }
      if(!idmLevels[i].buyside && lastL < idmLevels[i].price) { idmLevels[i].swept = true; sweptSell++; }
   }

   IDMStatus = StringFormat("%d IDM levels | BS swept:%d SS swept:%d", idmCount, sweptBuy, sweptSell);
}

bool InducementSwept(bool buyside)
{
   // Returns true if at least one IDM level on the correct side has been swept
   if(!UseInducement) return true;
   for(int i = 0; i < idmCount; i++)
      if(idmLevels[i].buyside == buyside && idmLevels[i].swept) return true;
   return false;
}

void DrawIDMLevels()
{
   ObjectsDeleteAll(0, IDMPFX);
   if(!DrawIDMLines) return;

   for(int i = 0; i < idmCount; i++) {
      string name = IDMPFX + IntegerToString(i);
      color  clr  = idmLevels[i].buyside ? ClrIDM_Bull : ClrIDM_Bear;
      if(idmLevels[i].swept) clr = ClrInactive;

      if(ObjectFind(0,name)<0) ObjectCreate(0,name,OBJ_HLINE,0,0,idmLevels[i].price);
      ObjectSetDouble(0,name,  OBJPROP_PRICE, idmLevels[i].price);
      ObjectSetInteger(0,name, OBJPROP_COLOR, clr);
      ObjectSetInteger(0,name, OBJPROP_STYLE, idmLevels[i].swept ? STYLE_DOT : STYLE_DASHDOT);
      ObjectSetInteger(0,name, OBJPROP_WIDTH, 1);
      ObjectSetString(0,name,  OBJPROP_TEXT,
         (idmLevels[i].buyside ? "IDM BSL" : "IDM SSL") +
         (idmLevels[i].swept ? " ✔SWEPT" : ""));
      ObjectSetInteger(0,name, OBJPROP_SELECTABLE, false);
   }
   ChartRedraw();
}

//════════════════════════════════════════════════════════════════════
//  MARKET MAKER BUY / SELL MODEL
//  MMBM: sell-side IDM/liq swept → bullish MSS → discount zone entry
//  MMSM: buy-side  IDM/liq swept → bearish MSS → premium  zone entry
//════════════════════════════════════════════════════════════════════

void DetectMMModel()
{
   mmModel.valid = false;
   if(!UseMMModel) { mmModel.buyModelActive = false; mmModel.sellModelActive = false; return; }

   bool sellSideSwept = LiquiditySwept(1) || InducementSwept(false);  // sellside = below price
   bool buySideSwept  = LiquiditySwept(-1) || InducementSwept(true);  // buyside  = above price

   double price = iClose(ActiveSymbol, StructureTF, 0);

   // ── MARKET MAKER BUY MODEL ────────────────────────────────────
   // Sequence: sell-side liquidity swept → MSS bullish → price in discount
   mmModel.buyModelActive = sellSideSwept &&
                            mssState.bullMSS &&
                            IsInDiscount(price);

   // ── MARKET MAKER SELL MODEL ───────────────────────────────────
   // Sequence: buy-side liquidity swept → MSS bearish → price in premium
   mmModel.sellModelActive = buySideSwept &&
                             mssState.bearMSS &&
                             IsInPremium(price);

   mmModel.valid = mmModel.buyModelActive || mmModel.sellModelActive;

   if(mmModel.buyModelActive)       MMModelStatus = "▲ MM BUY MODEL ACTIVE";
   else if(mmModel.sellModelActive) MMModelStatus = "▼ MM SELL MODEL ACTIVE";
   else if(sellSideSwept && mssState.bullMSS) MMModelStatus = "▲ Buy — await discount";
   else if(buySideSwept  && mssState.bearMSS) MMModelStatus = "▼ Sell — await premium";
   else if(sellSideSwept) MMModelStatus = "SS swept — await bull MSS";
   else if(buySideSwept)  MMModelStatus = "BS swept — await bear MSS";
   else                   MMModelStatus = "No sweep yet";

   // Draw sweep arrow only when the model first becomes active — not every bar.
   // Track previous state to detect the rising edge.
   if(DrawMMArrow) {
      static bool prevBuyModel  = false;
      static bool prevSellModel = false;
      bool newBuy  = mmModel.buyModelActive  && !prevBuyModel;
      bool newSell = mmModel.sellModelActive && !prevSellModel;
      if(newBuy || newSell) {
         ObjectsDeleteAll(0, MMBPFX);
         if(newBuy) {
            string n = MMBPFX+"BUY";
            if(ObjectFind(0,n)<0) ObjectCreate(0,n,OBJ_ARROW_UP,0,TimeCurrent(),iLow(ActiveSymbol,StructureTF,0));
            ObjectSetInteger(0,n,OBJPROP_COLOR,ClrMMBuy);
            ObjectSetInteger(0,n,OBJPROP_WIDTH,2);
            ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
         }
         if(newSell) {
            string n = MMBPFX+"SELL";
            if(ObjectFind(0,n)<0) ObjectCreate(0,n,OBJ_ARROW_DOWN,0,TimeCurrent(),iHigh(ActiveSymbol,StructureTF,0));
            ObjectSetInteger(0,n,OBJPROP_COLOR,ClrMMSell);
            ObjectSetInteger(0,n,OBJPROP_WIDTH,2);
            ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
         }
      }
      prevBuyModel  = mmModel.buyModelActive;
      prevSellModel = mmModel.sellModelActive;
   }
}

//════════════════════════════════════════════════════════════════════
//  ASIA SESSION BOX
//  Draws a filled rectangle covering the Asia session range
//  Rebuilds each day when the Asia range is finalised
//════════════════════════════════════════════════════════════════════

void DrawAsiaBox()
{
   if(!DrawAsiaSessionBox || AsiaHigh == 0 || AsiaLow == 0) return;

   // Anchor the box directly onto TODAY's date using computed timestamps,
   // rather than scanning bar history for a match. This avoids MT5 picking
   // up a stale/older bar when the session wraps midnight (19:00 SAST
   // yesterday -> 06:00 SAST today), and guarantees the box always draws on
   // today's chart, not lost back on yesterday's bars.
   datetime tc = TimeCurrent();
   datetime td = tc - (datetime)(tc % 86400);  // fast floor to today's server-day start

   int aSSrv = ToSrv(AsiaStartHour);   // e.g. 19:00 SAST -> broker hour
   int aESrv = ToSrv(AsiaEndHour);     // e.g. 06:00 SAST -> broker hour
   bool wraps = (aSSrv > aESrv);

   datetime boxStart, boxEnd;
   if(wraps) {
      // Session opened YESTERDAY at aSSrv broker-hour, closes TODAY at aESrv.
      boxStart = (td - 86400) + aSSrv * 3600;
      boxEnd   = td + aESrv * 3600;
   } else {
      // Non-wrapping session: both ends fall on today.
      boxStart = td + aSSrv * 3600;
      boxEnd   = td + aESrv * 3600;
   }

   string name = ABPFX + "BOX";
   if(ObjectFind(0, name) < 0) ObjectCreate(0, name, OBJ_RECTANGLE, 0, boxStart, AsiaLow, boxEnd, AsiaHigh);

   ObjectSetInteger(0, name, OBJPROP_TIME,  0, boxStart);
   ObjectSetInteger(0, name, OBJPROP_TIME,  1, boxEnd);
   ObjectSetDouble(0,  name, OBJPROP_PRICE, 0, AsiaLow);
   ObjectSetDouble(0,  name, OBJPROP_PRICE, 1, AsiaHigh);
   ObjectSetInteger(0, name, OBJPROP_COLOR, ClrAsiaBoxBorder);
   ObjectSetInteger(0, name, OBJPROP_STYLE, STYLE_SOLID);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, AsiaBoxWidth);
   ObjectSetInteger(0, name, OBJPROP_FILL,  true);
   ObjectSetInteger(0, name, OBJPROP_BACK,  true);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);

   // Range label
   string nLbl = ABPFX + "LBL";
   double rangePoints = (AsiaHigh - AsiaLow) / GetPoint();
   string lbl = StringFormat("Asia Range  %.0f pts", rangePoints);
   if(ObjectFind(0, nLbl) < 0) ObjectCreate(0, nLbl, OBJ_TEXT, 0, boxStart, AsiaHigh);
   ObjectSetInteger(0, nLbl, OBJPROP_TIME,  0, boxStart);
   ObjectSetDouble(0,  nLbl, OBJPROP_PRICE, AsiaHigh);
   ObjectSetString(0,  nLbl, OBJPROP_TEXT,  lbl);
   ObjectSetInteger(0, nLbl, OBJPROP_COLOR, ClrAsiaBoxBorder);
   ObjectSetInteger(0, nLbl, OBJPROP_FONTSIZE, 8);
   ObjectSetInteger(0, nLbl, OBJPROP_SELECTABLE, false);

   ChartRedraw();
}

//════════════════════════════════════════════════════════════════════
//  JUDAS SWING DETECTION
//  A false move at session open: price sweeps beyond the Asia high or
//  low, then reverses back through the Asia range — the reversal
//  direction is the (informational) signal. Pure detection/display,
//  does not feed into entries.
//════════════════════════════════════════════════════════════════════

// Returns the name of the session whose opening bar this is ("London" /
// "NY AM"), or "" if the current StructureTF bar is not a session-open bar.
string JudasSessionOpenName()
{
   MqlDateTime now; TimeToStruct(TimeCurrent(), now);
   int h = now.hour, m = now.min;
   int barMinutes = (int)(PeriodSeconds(StructureTF) / 60);

   int lonH = ToSrv(LondonStartHour);
   int nyH  = ToSrv(NewYorkStartHour);

   // "Open bar" = the StructureTF candle that contains the session's start hour
   if(UseLondonKZ && h==lonH && m < barMinutes) return "London";
   if(UseNYKZ     && h==nyH  && m < barMinutes) return "NY AM";
   return "";
}

void DetectJudasSwing()
{
   if(!UseJudasSwing) return;
   if(AsiaHigh <= 0 || AsiaLow <= 0) return;   // need a valid Asia range first

   datetime curBarTime = iTime(ActiveSymbol, StructureTF, 0);

   // ── Start a new watch window at session open ─────────────────────
   if(!judas.active) {
      string sess = JudasSessionOpenName();
      if(sess != "") {
         judas.active        = true;
         judas.sweepSeen      = false;
         judas.sweptHigh      = false;
         judas.sweepExtreme   = 0;
         judas.sweepTime      = 0;
         judas.confirmed       = false;
         judas.bullish         = false;
         judas.windowStart    = curBarTime;
         judas.barsWatched    = 0;
         judas.sessionName    = sess;
      }
      return;   // nothing more to do until a window is open
   }

   // ── Window already open — age it and check for timeout ──────────
   judas.barsWatched = (int)((curBarTime - judas.windowStart) / PeriodSeconds(StructureTF));
   if(judas.barsWatched > JudasWatchBars) {
      // Window expired without a confirmed reversal — drop it silently.
      judas.active = false;
      return;
   }

   double pt        = GetPoint();
   double minSweep  = JudasMinSweepPoints * pt;
   double range     = AsiaHigh - AsiaLow;
   double h1        = iHigh(ActiveSymbol, StructureTF, 1);
   double l1        = iLow(ActiveSymbol,  StructureTF, 1);
   double c1        = iClose(ActiveSymbol, StructureTF, 1);

   // ── Phase 1: look for the sweep beyond Asia high or low ──────────
   if(!judas.sweepSeen) {
      if(h1 > AsiaHigh + minSweep) {
         judas.sweepSeen    = true;
         judas.sweptHigh    = true;
         judas.sweepExtreme = h1;
         judas.sweepTime    = iTime(ActiveSymbol, StructureTF, 1);
      } else if(l1 < AsiaLow - minSweep) {
         judas.sweepSeen    = true;
         judas.sweptHigh    = false;
         judas.sweepExtreme = l1;
         judas.sweepTime    = iTime(ActiveSymbol, StructureTF, 1);
      }
      return;   // confirmation can't happen on the same bar as the sweep start
   }

   // Track a deeper sweep extreme if price keeps pushing the same direction
   if(judas.sweptHigh && h1 > judas.sweepExtreme) judas.sweepExtreme = h1;
   if(!judas.sweptHigh && l1 < judas.sweepExtreme) judas.sweepExtreme = l1;

   // ── Phase 2: look for the reversal back through the Asia range ──
   if(!judas.confirmed && range > 0) {
      if(judas.sweptHigh) {
         // Swept the high — bearish Judas needs price to reverse DOWN,
         // closing back below Asia high by at least JudasMinReversalPct of range.
         double reversalTarget = AsiaHigh - range * JudasMinReversalPct;
         if(c1 <= reversalTarget) {
            judas.confirmed       = true;
            judas.bullish          = false;
            judas.confirmedTime   = iTime(ActiveSymbol, StructureTF, 1);
            judas.confirmedPrice  = c1;
         }
      } else {
         // Swept the low — bullish Judas needs price to reverse UP,
         // closing back above Asia low by at least JudasMinReversalPct of range.
         double reversalTarget = AsiaLow + range * JudasMinReversalPct;
         if(c1 >= reversalTarget) {
            judas.confirmed       = true;
            judas.bullish          = true;
            judas.confirmedTime   = iTime(ActiveSymbol, StructureTF, 1);
            judas.confirmedPrice  = c1;
         }
      }

      if(judas.confirmed) {
         judas.lastSignalDate = curBarTime;
         if(NEE_JournalVerbose)
            Print("JUDAS | ", StringFormat("%s Judas Swing confirmed (%s) — swept %s, reversed",
                  judas.bullish?"Bullish":"Bearish", judas.sessionName,
                  judas.sweptHigh?"Asia high":"Asia low"));
         if(DrawJudasSwing) DrawJudasSwingMarks();
         DashboardDirty = true;
         judas.active = false;   // window done — this session's Judas swing is resolved
      }
   }
}

void DrawJudasSwingMarks()
{
   if(!judas.confirmed) return;
   color clr = judas.bullish ? ClrJudasBull : ClrJudasBear;
   string tag = IntegerToString((int)judas.sweepTime);

   // Sweep marker — arrow at the false-move extreme
   string nSweep = JPFX + "SWEEP_" + tag;
   if(ObjectFind(0, nSweep) < 0) ObjectCreate(0, nSweep, OBJ_ARROW, 0, judas.sweepTime, judas.sweepExtreme);
   ObjectSetInteger(0, nSweep, OBJPROP_TIME,  judas.sweepTime);
   ObjectSetDouble(0,  nSweep, OBJPROP_PRICE, judas.sweepExtreme);
   ObjectSetInteger(0, nSweep, OBJPROP_ARROWCODE, 159);   // small diamond — marks the trap point
   ObjectSetInteger(0, nSweep, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, nSweep, OBJPROP_WIDTH, 2);
   ObjectSetInteger(0, nSweep, OBJPROP_SELECTABLE, false);

   // Reversal marker — arrow at the confirmation candle
   string nRev = JPFX + "REV_" + tag;
   if(ObjectFind(0, nRev) < 0) ObjectCreate(0, nRev, OBJ_ARROW, 0, judas.confirmedTime, judas.confirmedPrice);
   ObjectSetInteger(0, nRev, OBJPROP_TIME,  judas.confirmedTime);
   ObjectSetDouble(0,  nRev, OBJPROP_PRICE, judas.confirmedPrice);
   ObjectSetInteger(0, nRev, OBJPROP_ARROWCODE, judas.bullish ? 233 : 234);   // up/down arrow
   ObjectSetInteger(0, nRev, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, nRev, OBJPROP_WIDTH, 3);
   ObjectSetInteger(0, nRev, OBJPROP_SELECTABLE, false);

   // Label
   string nLbl2 = JPFX + "LBL_" + tag;
   string txt  = StringFormat("Judas Swing (%s)  %s", judas.sessionName, judas.bullish?"▲ Bullish":"▼ Bearish");
   if(ObjectFind(0, nLbl2) < 0) ObjectCreate(0, nLbl2, OBJ_TEXT, 0, judas.confirmedTime, judas.confirmedPrice);
   ObjectSetInteger(0, nLbl2, OBJPROP_TIME,  judas.confirmedTime);
   ObjectSetDouble(0,  nLbl2, OBJPROP_PRICE, judas.confirmedPrice + (judas.bullish ? -10 : 10) * GetPoint());
   ObjectSetString(0,  nLbl2, OBJPROP_TEXT,  txt);
   ObjectSetInteger(0, nLbl2, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, nLbl2, OBJPROP_FONTSIZE, 8);
   ObjectSetInteger(0, nLbl2, OBJPROP_SELECTABLE, false);

   ChartRedraw();
}

//════════════════════════════════════════════════════════════════════
//  BUILD PENDING ZONES — registers ALL valid zones at M15 bar close
//  Does NOT require price to be in the zone yet.
//  Price entry is detected on every M1 bar by ScanZoneEntry().
//════════════════════════════════════════════════════════════════════

void BuildPendingSetup(int htfBias, int amdPhase)
{
   // Clear existing zone list
   ArrayResize(pendingZones, MaxPendingZones);
   pendingZoneCount = 0;

   double ask   = GetAsk(), bid = GetBid(), pt = GetPoint();
   double slPts = RT_StopLossPoints * pt;
   double tpPts = slPts * TakeProfitRatio;

   // ── Top-level liquidity / AMD gates ─────────────────────────────
   bool longOK  = (htfBias > 0 && amdPhase == 1  && LiquiditySwept(1));
   bool shortOK = (htfBias < 0 && amdPhase == -1 && LiquiditySwept(-1));
   if(!longOK && !shortOK) { ExecStatus = "No AMD/Liq confluence"; return; }

   bool cisdLong  = CISDConfirmed(true);
   bool cisdShort = CISDConfirmed(false);
   bool mssLong   = MSSConfirmed(true);
   bool mssShort  = MSSConfirmed(false);

   // MM Model gate — requires full MMBM/MMSM sequence
   bool mmLong    = !UseMMModel || mmModel.buyModelActive;
   bool mmShort   = !UseMMModel || mmModel.sellModelActive;

   // Premium / Discount gate — buy only from discount, sell only from premium
   double curPrice = iClose(ActiveSymbol, StructureTF, 0);
   bool   inDisc   = IsInDiscount(curPrice);
   bool   inPrem   = IsInPremium(curPrice);

   // ── REGISTER LONG ZONES (MMBM) ──────────────────────────────────
   // Full sequence: sellside swept → CISD bull → MSS bull → discount zone → FVG/OB
   if(longOK && cisdLong && mssLong && mmLong && inDisc) {
      for(int i = 0; i < ArraySize(fvgZones) && pendingZoneCount < MaxPendingZones; i++) {
         if(!fvgZones[i].bullish || fvgZones[i].mitigated) continue;
         if(!ZoneHasSessionConfluence(fvgZones[i].top, fvgZones[i].bottom)) continue;
         double sl = fvgZones[i].bottom - slPts * 0.3;
         double tp = fvgZones[i].top + tpPts;
         if(UseTPAtLiquidity) { double ltp=GetLiquidityTP(1); if(ltp>0&&(ltp-fvgZones[i].top)>=slPts) tp=ltp; }
         AddPendingZone(true, fvgZones[i].top, fvgZones[i].bottom, sl, tp,
                        "MMBM | Discount FVG | CISD+MSS");
      }
      for(int i = 0; i < ArraySize(obZones) && pendingZoneCount < MaxPendingZones; i++) {
         if(!obZones[i].bullish || obZones[i].mitigated) continue;
         if(!ZoneHasSessionConfluence(obZones[i].top, obZones[i].bottom)) continue;
         double sl = obZones[i].bottom - slPts * 0.2;
         double tp = obZones[i].top + tpPts;
         if(UseTPAtLiquidity) { double ltp=GetLiquidityTP(1); if(ltp>0&&(ltp-obZones[i].top)>=slPts) tp=ltp; }
         AddPendingZone(true, obZones[i].top, obZones[i].bottom, sl, tp,
                        "MMBM | Discount OB | CISD+MSS");
      }
   } else if(longOK) {
      if(!cisdLong)   ExecStatus = "Await Bull CISD";
      else if(!mssLong)  ExecStatus = "Await Bull MSS";
      else if(!mmLong)   ExecStatus = "Await MM Buy Model";
      else if(!inDisc)   ExecStatus = "In Premium — await discount pullback";
   }

   // ── REGISTER SHORT ZONES (MMSM) ─────────────────────────────────
   // Full sequence: buyside swept → CISD bear → MSS bear → premium zone → FVG/OB
   if(shortOK && cisdShort && mssShort && mmShort && inPrem) {
      for(int i = 0; i < ArraySize(fvgZones) && pendingZoneCount < MaxPendingZones; i++) {
         if(fvgZones[i].bullish || fvgZones[i].mitigated) continue;
         if(!ZoneHasSessionConfluence(fvgZones[i].top, fvgZones[i].bottom)) continue;
         double sl = fvgZones[i].top + slPts * 0.3;
         double tp = fvgZones[i].bottom - tpPts;
         if(UseTPAtLiquidity) { double ltp=GetLiquidityTP(-1); if(ltp>0&&(fvgZones[i].bottom-ltp)>=slPts) tp=ltp; }
         AddPendingZone(false, fvgZones[i].top, fvgZones[i].bottom, sl, tp,
                        "MMSM | Premium FVG | CISD+MSS");
      }
      for(int i = 0; i < ArraySize(obZones) && pendingZoneCount < MaxPendingZones; i++) {
         if(obZones[i].bullish || obZones[i].mitigated) continue;
         if(!ZoneHasSessionConfluence(obZones[i].top, obZones[i].bottom)) continue;
         double sl = obZones[i].top + slPts * 0.2;
         double tp = obZones[i].bottom - tpPts;
         if(UseTPAtLiquidity) { double ltp=GetLiquidityTP(-1); if(ltp>0&&(obZones[i].bottom-ltp)>=slPts) tp=ltp; }
         AddPendingZone(false, obZones[i].top, obZones[i].bottom, sl, tp,
                        "MMSM | Premium OB | CISD+MSS");
      }
   } else if(shortOK) {
      if(!cisdShort)  ExecStatus = "Await Bear CISD";
      else if(!mssShort) ExecStatus = "Await Bear MSS";
      else if(!mmShort)  ExecStatus = "Await MM Sell Model";
      else if(!inPrem)   ExecStatus = "In Discount — await premium pullback";
   }

   if(pendingZoneCount > 0) {
      ExecStatus = IntegerToString(pendingZoneCount) + " zone(s) active — watching M1";
      if(LogExecutionDetail)
         Print("BuildPendingSetup: ", pendingZoneCount, " zones registered | ",
               ActiveSymbol, " | AMD:", amdPhase, " | H4bias:", htfBias);
   } else if(longOK || shortOK) {
      ExecStatus = "Gates passed but no FVG/OB found";
   }

   DashboardDirty = true;
}

void AddPendingZone(bool isBuy, double top, double bot, double sl, double tp, string reason)
{
   if(pendingZoneCount >= MaxPendingZones) return;
   pendingZones[pendingZoneCount].active     = true;
   pendingZones[pendingZoneCount].isBuy      = isBuy;
   pendingZones[pendingZoneCount].zoneTop    = top;
   pendingZones[pendingZoneCount].zoneBottom = bot;
   pendingZones[pendingZoneCount].sl         = sl;
   pendingZones[pendingZoneCount].tp         = tp;
   pendingZones[pendingZoneCount].reason     = reason;
   pendingZones[pendingZoneCount].createdAt  = TimeCurrent();
   pendingZoneCount++;
}

//════════════════════════════════════════════════════════════════════
//  SCAN ZONE ENTRY — runs on every M1 bar
//  Checks if price has entered any registered zone.
//  Fires execution the moment price touches the zone boundary.
//════════════════════════════════════════════════════════════════════
//  PROTECTION — evaluates daily loss limit and consecutive loss cap.
//  Called before any trade entry attempt. Sets TradingHalted if a
//  limit is breached.
//════════════════════════════════════════════════════════════════════
void CheckProtection()
{
   if(TradingHalted) return;   // already halted — nothing new to check

   double balance = AccountInfoDouble(ACCOUNT_BALANCE);
   // Closed P&L today = balance change since session open
   DailyClosedPnL = balance - DailyStartBalance;

   // ── 1. Daily loss limit — percentage ─────────────────────────
   if(DailyLossLimitPct > 0 && DailyStartBalance > 0) {
      double limitAmt = DailyStartBalance * (DailyLossLimitPct / 100.0);
      if(DailyClosedPnL <= -limitAmt) {
         TradingHalted = true;
         HaltReason    = StringFormat("Daily loss limit hit (%.1f%% = %.2f)",
                                      DailyLossLimitPct, limitAmt);
         Print("MMN PROTECTION: ", HaltReason);
         DashboardDirty = true;
         return;
      }
   }

   // ── 2. Daily loss limit — fixed amount ────────────────────────
   if(DailyLossLimitAmount > 0 && DailyClosedPnL <= -DailyLossLimitAmount) {
      TradingHalted = true;
      HaltReason    = StringFormat("Daily loss limit hit (%.2f)", DailyLossLimitAmount);
      Print("MMN PROTECTION: ", HaltReason);
      DashboardDirty = true;
      return;
   }

   // ── 3. Consecutive loss cap ───────────────────────────────────
   if(MaxConsecutiveLosses > 0 && ConsecutiveLosses >= MaxConsecutiveLosses) {
      TradingHalted = true;
      HaltReason    = StringFormat("%d consecutive losses — paused until next day",
                                   ConsecutiveLosses);
      Print("MMN PROTECTION: ", HaltReason);
      DashboardDirty = true;
   }
}

void ScanZoneEntry()
{
   if(pendingZoneCount <= 0) return;
   CheckProtection();
   if(TradingHalted) { ExecStatus = "HALTED: " + HaltReason; return; }
   if(TradesToday >= RT_MaxTradesPerDay) return;
   if(GetSpread() > RT_MaxSpreadPoints)  return;
   if(TimeCurrent() - LastEntryTime < RT_EntryCooldownSec) return;

   double ask  = GetAsk(), bid = GetBid(), pt = GetPoint();
   double tol  = RT_ZoneTolerance * pt;

   for(int i = 0; i < pendingZoneCount; i++) {
      if(!pendingZones[i].active) continue;

      // Expire stale zones
      if(TimeCurrent() - pendingZones[i].createdAt > RT_SetupExpirySec) {
         pendingZones[i].active = false;
         if(LogExecutionDetail)
            Print("Zone expired: ", pendingZones[i].reason, " | ",
                  DoubleToString(pendingZones[i].zoneBottom,(int)SymbolInfoInteger(ActiveSymbol,SYMBOL_DIGITS)),
                  "–", DoubleToString(pendingZones[i].zoneTop,(int)SymbolInfoInteger(ActiveSymbol,SYMBOL_DIGITS)));
         continue;
      }

      bool isBuy = pendingZones[i].isBuy;
      double price = isBuy ? ask : bid;

      // Price entered zone (with tolerance buffer)
      bool inZone = (price >= pendingZones[i].zoneBottom - tol &&
                     price <= pendingZones[i].zoneTop    + tol);

      if(!inZone) continue;

      // Optional OTE filter at execution time
      if(UseOTE && !SkipOTEAtExecution && !PriceInOTE(isBuy)) {
         ExecStatus = "In zone but outside OTE";
         continue;
      }

      // Optional M1 trigger
      if(UseM1EntryTrigger && !SkipM1AtExecution) {
         // Copy zone to pending so M1Triggered() can reference it
         pending = pendingZones[i];
         if(!M1Triggered()) {
            ExecStatus = "In zone — await M1 trigger";
            continue;
         }
      }

      // All checks passed — set pending and fire
      pending = pendingZones[i];
      pendingZones[i].active = false;   // consume this zone

      if(LogExecutionDetail)
         Print("Zone entry detected: ", pending.reason,
               " | Price:", price,
               " | Zone:[", pending.zoneBottom, "–", pending.zoneTop, "]");

      int tradesBefore = TradesToday;
      TryExecute();

      // Stop scanning after one execution per M1 bar — TryExecute() only
      // increments TradesToday on an actual fill (it can also return early
      // on a failed check), so comparing before/after is the correct way to
      // detect "did a trade really happen this scan iteration".
      if(TradesToday > tradesBefore) break;
   }

   // Cleanup consumed/expired zones — compact array
   int write = 0;
   for(int i = 0; i < pendingZoneCount; i++)
      if(pendingZones[i].active) pendingZones[write++] = pendingZones[i];
   pendingZoneCount = write;

   // Update status
   if(pendingZoneCount > 0)
      ExecStatus = IntegerToString(pendingZoneCount) + " zone(s) watching";
   DashboardDirty = true;
}

//════════════════════════════════════════════════════════════════════
//  EXECUTION ENGINE — fixed filling mode, SL/TP validation, retry
//════════════════════════════════════════════════════════════════════

// Detect which filling mode the active symbol supports
// Priority: RETURN → IOC → FOK  (SA ECN brokers most commonly support RETURN)

//════════════════════════════════════════════════════════════════════
//  EXECUTION PRECISION HELPERS
//════════════════════════════════════════════════════════════════════

// ── Atomic tick snapshot — most accurate price at this instant ────
struct TickSnap { double ask; double bid; double last; double spread; };

TickSnap GetCurrentTick()
{
   MqlTick tick;
   TickSnap snap;
   if(SymbolInfoTick(ActiveSymbol, tick)) {
      snap.ask    = tick.ask;
      snap.bid    = tick.bid;
      snap.last   = tick.last;
      snap.spread = tick.ask - tick.bid;
   } else {
      snap.ask    = SymbolInfoDouble(ActiveSymbol, SYMBOL_ASK);
      snap.bid    = SymbolInfoDouble(ActiveSymbol, SYMBOL_BID);
      snap.last   = snap.bid;
      snap.spread = snap.ask - snap.bid;
   }
   return snap;
}

// ── ATR indicator handle cache ────────────────────────────────────
// Creating/releasing a handle on every execution call is expensive
// (each iATR() spawns a new background indicator). Cache it keyed
// by timeframe and release it in OnDeinit.
static int   g_atrHandle = INVALID_HANDLE;
static ENUM_TIMEFRAMES g_atrTF = PERIOD_CURRENT;

int GetATRHandle(ENUM_TIMEFRAMES tf)
{
   if(g_atrHandle != INVALID_HANDLE && g_atrTF == tf)
      return g_atrHandle;
   if(g_atrHandle != INVALID_HANDLE)
      IndicatorRelease(g_atrHandle);
   g_atrHandle = iATR(ActiveSymbol, tf, ATR_Period);
   g_atrTF     = tf;
   return g_atrHandle;
}

// ── ATR-based dynamic SL ──────────────────────────────────────────
// More adaptive than fixed points — widens during volatile sessions,
// tightens during quiet ones. Uses M15 ATR by default.
double CalcATR_SL(ENUM_TIMEFRAMES tf)
{
   int handle = GetATRHandle(tf);
   if(handle == INVALID_HANDLE) return RT_StopLossPoints * GetPoint();
   double atr[1];
   if(CopyBuffer(handle, 0, 1, 1, atr) != 1) return RT_StopLossPoints * GetPoint();
   double slDist = atr[0] * ATR_Multiplier;
   // Safety: don't let ATR SL be less than 40% of fixed SL
   double minSL  = RT_StopLossPoints * GetPoint() * 0.4;
   return MathMax(slDist, minSL);
}

// ── Lot size calculated fresh from current balance + current SL ───
// Ensures correct risk % even if balance changed since zone was built
// Rounds a partial-close volume down to the broker's lot step, respecting
// the minimum tradeable volume. Returns 0 if rounding would fall below the
// minimum (caller should skip the partial close in that case).
double NormaliseVolume(double vol)
{
   double lotMin  = SymbolInfoDouble(ActiveSymbol, SYMBOL_VOLUME_MIN);
   double lotStep = SymbolInfoDouble(ActiveSymbol, SYMBOL_VOLUME_STEP);
   if(lotStep <= 0) return 0;
   double rounded = MathFloor(vol / lotStep) * lotStep;
   if(rounded < lotMin) return 0;
   return rounded;
}

double CalcPreciseLot(double slDist)
{
   double lotMin  = SymbolInfoDouble(ActiveSymbol, SYMBOL_VOLUME_MIN);
   double lotMax  = SymbolInfoDouble(ActiveSymbol, SYMBOL_VOLUME_MAX);
   double lotStep = SymbolInfoDouble(ActiveSymbol, SYMBOL_VOLUME_STEP);
   double lot;

   if(RiskMode == RISK_FIXED_LOT) {
      // ── Mode 3: manual lot — just normalise to broker step ───
      lot = FixedLotSize;
   } else {
      // ── Mode 1 & 2: calculate lot from a risk amount ─────────
      double riskAmt;
      if(RiskMode == RISK_FIXED_AMOUNT) {
         riskAmt = RiskFixedAmount;
      } else {
         // RISK_PERCENT: X% of current account balance
         riskAmt = AccountInfoDouble(ACCOUNT_BALANCE) * (RiskPercent / 100.0);
      }
      double tickVal  = SymbolInfoDouble(ActiveSymbol, SYMBOL_TRADE_TICK_VALUE);
      double tickSize = SymbolInfoDouble(ActiveSymbol, SYMBOL_TRADE_TICK_SIZE);
      if(tickVal <= 0 || tickSize <= 0 || slDist <= 0 || riskAmt <= 0)
         return NormaliseVolume(MathMax(lotMin, FixedLotSize));
      double slValue = (slDist / tickSize) * tickVal;   // cost of 1 lot stopped out
      if(slValue <= 0)
         return NormaliseVolume(MathMax(lotMin, FixedLotSize));
      lot = riskAmt / slValue;
   }

   // ── Apply hard lot cap ────────────────────────────────────────
   if(MaxLotCap > 0) lot = MathMin(lot, MaxLotCap);

   // ── Normalise to broker step and clamp to broker limits ──────
   lot = MathFloor(lot / lotStep) * lotStep;
   lot = MathMax(lot, lotMin);
   lot = MathMin(lot, lotMax);
   return lot;
}

// ── Zone quality filter ───────────────────────────────────────────
// Only enter if price is in the "better" portion of the zone.
// For a buy: better = closer to zone bottom (cheaper entry).
// For a sell: better = closer to zone top (higher entry).
// ZoneQualityPct=0.60 means price must be within 60% from the ideal edge.
bool ZoneQualityOK(bool isBuy, double price, double zoneBot, double zoneTop)
{
   if(!ZoneQualityFilter) return true;
   double range    = zoneTop - zoneBot;
   if(range <= 0)  return true;
   double threshold = range * ZoneQualityPct;
   if(isBuy)
      return (price <= zoneBot + threshold);   // buy: near bottom of zone
   else
      return (price >= zoneTop - threshold);   // sell: near top of zone
}

// ── ATR spread filter ─────────────────────────────────────────────
// Blocks execution if spread is abnormally wide (news spikes).
// Returns true if spread is acceptable.
bool SpreadOK_ATR()
{
   if(MaxATR_SpreadRatio <= 0) return true;
   int    handle = GetATRHandle(StructureTF);
   if(handle == INVALID_HANDLE) return true;
   double atr[1];
   if(CopyBuffer(handle, 0, 1, 1, atr) != 1) return true;
   double spreadPts = GetSpread() * GetPoint();
   bool   ok        = (spreadPts <= atr[0] * MaxATR_SpreadRatio);
   if(!ok && LogExecutionDetail)
      Print("ATR spread filter: spread=", spreadPts, " ATR×ratio=", atr[0]*MaxATR_SpreadRatio);
   return ok;
}

// ── Wait for spread to tighten ────────────────────────────────────
// Polls spread for up to SpreadWaitSeconds before giving up.
bool WaitForSpread()
{
   if(SpreadWaitSeconds <= 0) return (GetSpread() <= RT_MaxSpreadPoints);
   ulong deadline = GetTickCount64() + (ulong)(SpreadWaitSeconds * 1000);
   while(GetTickCount64() < deadline) {
      if(GetSpread() <= RT_MaxSpreadPoints) return true;
      Sleep(200);
   }
   return false;
}

// ── Normalise price to broker tick size ───────────────────────────
double NormalisePrice(double price)
{
   double tickSize = SymbolInfoDouble(ActiveSymbol, SYMBOL_TRADE_TICK_SIZE);
   if(tickSize <= 0) tickSize = GetPoint();
   return MathRound(price / tickSize) * tickSize;
}

ENUM_ORDER_TYPE_FILLING GetFillMode()
{
   if(!AutoFillMode) return ORDER_FILLING_RETURN;

   long modes = SymbolInfoInteger(ActiveSymbol, SYMBOL_FILLING_MODE);

   // RETURN is used when neither FOK nor IOC is explicitly required
   // Most SA ECN brokers (e.g. Exness, HFM, Tickmill) default to RETURN
   bool supportsFOK = ((modes & 1) != 0);   // bit 0 = FOK
   bool supportsIOC = ((modes & 2) != 0);   // bit 1 = IOC

   if(!supportsFOK && !supportsIOC)
      return ORDER_FILLING_RETURN;   // broker wants RETURN — most common on ECN
   if(supportsIOC)
      return ORDER_FILLING_IOC;      // preferred over FOK for partial fills
   return ORDER_FILLING_FOK;
}

// Build a list of all fill modes supported by the active symbol (for retry cycling)
void GetSupportedFillModes(ENUM_ORDER_TYPE_FILLING &result[], int &count)
{
   long modes = SymbolInfoInteger(ActiveSymbol, SYMBOL_FILLING_MODE);
   bool supportsFOK = ((modes & 1) != 0);
   bool supportsIOC = ((modes & 2) != 0);
   count = 0;
   ArrayResize(result, 3);

   // Always add RETURN first — works when broker doesn't require explicit mode
   result[count++] = ORDER_FILLING_RETURN;
   if(supportsIOC) result[count++] = ORDER_FILLING_IOC;
   if(supportsFOK) result[count++] = ORDER_FILLING_FOK;
}

// Enforce broker minimum stop level on SL and TP
void ValidateSLTP(double price, bool isBuy, double &sl, double &tp)
{
   if(!EnforceMinStopLevel) return;

   double pt      = GetPoint();
   long   minStop = SymbolInfoInteger(ActiveSymbol, SYMBOL_TRADE_STOPS_LEVEL);
   double minDist = minStop * pt;

   if(minDist <= 0) minDist = RT_StopLossPoints * pt * 0.3;   // fallback if broker returns 0

   int digs = (int)SymbolInfoInteger(ActiveSymbol, SYMBOL_DIGITS);

   if(isBuy) {
      // SL must be at least minDist below price
      double minSL = price - minDist;
      if(sl > minSL) {
         if(LogExecutionDetail)
            Print("SL adjusted: ", sl, " → ", minSL, " (minStop=", minStop, " pts)");
         sl = NormalizeDouble(minSL, digs);
      }
      // TP must be at least minDist above price
      if(tp > 0 && tp < price + minDist) {
         double minTP = price + minDist * 2;
         if(LogExecutionDetail)
            Print("TP adjusted: ", tp, " → ", minTP);
         tp = NormalizeDouble(minTP, digs);
      }
   } else {
      // SL must be at least minDist above price
      double minSL = price + minDist;
      if(sl < minSL) {
         if(LogExecutionDetail)
            Print("SL adjusted: ", sl, " → ", minSL, " (minStop=", minStop, " pts)");
         sl = NormalizeDouble(minSL, digs);
      }
      // TP must be at least minDist below price
      if(tp > 0 && tp > price - minDist) {
         double minTP = price - minDist * 2;
         if(LogExecutionDetail)
            Print("TP adjusted: ", tp, " → ", minTP);
         tp = NormalizeDouble(minTP, digs);
      }
   }
}

// Check if a broker error code is retriable
bool IsRetriableError(uint code)
{
   return (code == 10004 || // REQUOTE
           code == 10006 || // REQUEST_REJECTED
           code == 10007 || // REQUEST_CANCEL
           code == 10012 || // TIMEOUT
           code == 10013 || // INVALID (sometimes transient)
           code == 10014 || // INVALID VOLUME
           code == 10016 || // INVALID STOPS
           code == 10018 || // MARKET CLOSED
           code == 10021);  // NO QUOTES
}

void TryExecute()
{
   int    digs = (int)SymbolInfoInteger(ActiveSymbol, SYMBOL_DIGITS);
   double pt   = GetPoint();

   // 0. Bias alignment — block trade if H4 + Daily don't agree with direction
   string biasReason;
   if(!BiasAlignedForTrade(pending.isBuy, biasReason)) {
      ExecStatus     = biasReason;
      DashboardDirty = true;
      if(LogExecutionDetail)
         Print("EXEC BLOCKED (bias) | ", biasReason,
               " | Direction: ", pending.isBuy ? "BUY" : "SELL");
      return;
   }

   // 1. Atomic tick snapshot for most accurate price
   TickSnap tick = GetCurrentTick();
   double ask    = UseTickRefresh ? tick.ask : GetAsk();
   double bid    = UseTickRefresh ? tick.bid : GetBid();
   double price  = pending.isBuy ? ask : bid;

   // 2. Zone check with tolerance buffer
   double tol = RT_ZoneTolerance * pt;
   if(price < pending.zoneBottom - tol || price > pending.zoneTop + tol) {
      ExecStatus = "Price left zone"; pending.active = false; DashboardDirty = true;
      if(LogExecutionDetail)
         Print("EXEC BLOCKED | Price:", price,
               " Zone:[", pending.zoneBottom-tol, "-", pending.zoneTop+tol, "]");
      return;
   }

   // 3. Zone quality filter: only enter in the better portion of zone
   if(!ZoneQualityOK(pending.isBuy, price, pending.zoneBottom, pending.zoneTop)) {
      ExecStatus = "Zone quality: price not optimal yet"; DashboardDirty = true; return;
   }

   // 4. OTE re-check (optional)
   if(UseOTE && !SkipOTEAtExecution && !PriceInOTE(pending.isBuy)) {
      ExecStatus = "Outside OTE zone"; DashboardDirty = true; return;
   }

   // 5. M5 / M1 confirmations
   if(UseM5Confirmation && !SkipM5AtExecution && !M5Confirmed()) {
      ExecStatus = "Awaiting M5 confirm"; DashboardDirty = true; return;
   }
   if(UseM1EntryTrigger && !SkipM1AtExecution && !M1Triggered()) {
      ExecStatus = "Awaiting M1 trigger"; DashboardDirty = true; return;
   }

   // 6. ATR spread filter: block during news spikes
   if(!SpreadOK_ATR()) {
      ExecStatus = "Spread/ATR too high - news?"; DashboardDirty = true; return;
   }

   // 7. Wait for spread to tighten before firing
   if(!WaitForSpread()) {
      ExecStatus = "Spread wide after " + IntegerToString(SpreadWaitSeconds) + "s";
      DashboardDirty = true; return;
   }

   // 8. Dynamic SL recalculated from CURRENT tick price
   //    ATR-based adapts to volatility; fixed uses RT_ preset value
   double slDist = UseATR_SL ? CalcATR_SL(StructureTF) : RT_StopLossPoints * pt;
   double tpDist = slDist * TakeProfitRatio;

   // SL/TP from live price, not stale zone-build price
   double sl = NormalisePrice(pending.isBuy ? price - slDist : price + slDist);
   double tp = NormalisePrice(pending.isBuy ? price + tpDist : price - tpDist);

   // Override TP with registered liquidity target if it provides better RR
   if(UseTPAtLiquidity && pending.tp > 0) {
      double liqDist = pending.isBuy ? (pending.tp - price) : (price - pending.tp);
      if(liqDist >= slDist)
         tp = NormalisePrice(pending.tp);
   }

   // 9. Enforce broker minimum stop distance
   ValidateSLTP(price, pending.isBuy, sl, tp);

   // 10. Lot size — CalcPreciseLot() handles all RiskMode cases:
   //     RISK_PERCENT → auto-sizes from current balance, RISK_FIXED_AMOUNT → fixed currency,
   //     RISK_FIXED_LOT → returns FixedLotSize directly. Always recalcs at execution
   //     so the size reflects the current balance, not the balance when the zone formed.
   double lot = CalcPreciseLot(slDist);

   // 11. Detect symbol fill modes
   ENUM_ORDER_TYPE_FILLING fillModes[];
   int fillCount = 0;
   GetSupportedFillModes(fillModes, fillCount);
   ENUM_ORDER_TYPE_FILLING fillMode = fillModes[0];
   trade.SetTypeFilling(fillMode);
   trade.SetDeviationInPoints(RT_MaxSlippagePoints);

   if(LogExecutionDetail)
      Print("EXEC | ", (pending.isBuy ? "BUY" : "SELL"),
            " ", DoubleToString(lot, 2), "L",
            " Price:", DoubleToString(price, digs),
            " SL:", DoubleToString(sl, digs),
            " TP:", DoubleToString(tp, digs),
            " slPts:", DoubleToString(slDist / pt, 1),
            " Fill:", EnumToString(fillMode),
            " Sprd:", GetSpread(), "pts",
            " | ", pending.reason);

   // 12. Limit order mode: exact entry price, zero slippage
   if(UseLimitOrders) {
      double limitPx = pending.isBuy
                       ? NormalisePrice(pending.zoneBottom)
                       : NormalisePrice(pending.zoneTop);
      bool limitOK = pending.isBuy
         ? trade.BuyLimit (lot, limitPx, ActiveSymbol, sl, tp,
                           ORDER_TIME_GTC, 0, pending.reason)
         : trade.SellLimit(lot, limitPx, ActiveSymbol, sl, tp,
                           ORDER_TIME_GTC, 0, pending.reason);
      if(limitOK) {
         TradesToday++;
         LastEntryTime  = TimeCurrent();
         LastSignal     = (pending.isBuy ? "▲ BUY LMT " : "▼ SELL LMT ") + pending.reason;
         ExecStatus     = "✔ Limit @ " + DoubleToString(limitPx, digs);
         pending.active = false;
         DashboardDirty = true;
         Print("✔ LIMIT | ", ActiveSymbol, " @ ", limitPx,
               " SL:", sl, " TP:", tp, " #", trade.ResultOrder());
      } else {
         ExecStatus = "✘ Limit failed: " + trade.ResultRetcodeDescription();
         Print("LIMIT FAILED: ", trade.ResultRetcode(),
               " – ", trade.ResultRetcodeDescription());
      }
      return;
   }

   // 13. Market order with retry, refreshing price on each attempt
   bool ok = false; uint retCode = 0;

   for(int attempt = 1; attempt <= OrderRetryCount; attempt++) {
      TickSnap rt = GetCurrentTick();
      ask   = rt.ask; bid = rt.bid;
      price = pending.isBuy ? ask : bid;

      // Recalculate SL/TP from refreshed price on every retry
      sl = NormalisePrice(pending.isBuy ? price - slDist : price + slDist);
      tp = NormalisePrice(pending.isBuy ? price + tpDist : price - tpDist);
      ValidateSLTP(price, pending.isBuy, sl, tp);

      int modeIdx = MathMin(attempt - 1, fillCount - 1);
      trade.SetTypeFilling(fillModes[modeIdx]);

      ok = pending.isBuy
         ? trade.Buy (lot, ActiveSymbol, ask, sl, tp, pending.reason)
         : trade.Sell(lot, ActiveSymbol, bid, sl, tp, pending.reason);

      retCode = trade.ResultRetcode();
      if(ok && retCode == TRADE_RETCODE_DONE) break;

      if(LogExecutionDetail)
         Print("RETRY ", attempt, "/", OrderRetryCount,
               " Fill:", EnumToString(fillModes[modeIdx]),
               " Code:", retCode, " – ", trade.ResultRetcodeDescription());

      if(!IsRetriableError(retCode)) break;
      Sleep(OrderRetryDelayMS);
   }

   // 14. Result
   if(ok && retCode == TRADE_RETCODE_DONE) {
      TradesToday++;
      LastEntryTime  = TimeCurrent();
      LastSignal     = (pending.isBuy ? "▲ BUY " : "▼ SELL ") + pending.reason;
      ExecStatus     = "✔ Filled @ " + DoubleToString(price, digs)
                     + "  SL:" + DoubleToString(sl, digs);
      DashboardDirty = true;

      TradeRecord r;
      r.ticket    = trade.ResultOrder();
      r.beMoved   = false;
      r.openPrice = price; r.sl = sl; r.tp = tp;
      r.useLadder = false;   // legacy market-execution path doesn't use the TP ladder
      r.isBuy     = pending.isBuy;
      r.tp1 = 0; r.tp2 = 0; r.tp3 = 0;
      r.tp1Done = false; r.tp2Done = false;
      r.initialVolume = lot;
      int sz = ArraySize(managedTrades);
      ArrayResize(managedTrades, sz + 1);
      managedTrades[sz] = r;

      Print("✔ EXECUTED | ", (pending.isBuy ? "BUY" : "SELL"),
            " ", DoubleToString(lot, 2), "L | ", ActiveSymbol,
            " @ ", DoubleToString(price, digs),
            " SL:", DoubleToString(sl, digs),
            " TP:", DoubleToString(tp, digs),
            " ATR:", UseATR_SL,
            " #", r.ticket, " | ", pending.reason);

      pending.active = false;
   } else {
      ExecStatus = "✘ Code " + IntegerToString(retCode)
                 + ": " + trade.ResultRetcodeDescription();
      DashboardDirty = true;
      Print("✘ REJECTED | Code:", retCode,
            " SL:", sl, " TP:", tp,
            " MinStop:", SymbolInfoInteger(ActiveSymbol, SYMBOL_TRADE_STOPS_LEVEL),
            " Spread:", GetSpread(), "pts",
            " Fill:", EnumToString(fillMode));
   }
}
//════════════════════════════════════════════════════════════════════
//  M5 CONFIRMATION TRIGGER
//════════════════════════════════════════════════════════════════════

bool M5Confirmed()
{
   int count = MathMin(CandleConfirmCount, 3);
   int bulls=0, bears=0;
   for(int i=1; i<=count; i++) {
      double o=iOpen(ActiveSymbol,ConfirmTF,i), c=iClose(ActiveSymbol,ConfirmTF,i);
      if(c>o) bulls++; else if(c<o) bears++;
   }
   if(pending.isBuy  && bulls>=count) return true;
   if(!pending.isBuy && bears>=count) return true;

   // Pin bar / rejection candle
   double lo=iOpen(ActiveSymbol,ConfirmTF,1), lc=iClose(ActiveSymbol,ConfirmTF,1);
   double lh=iHigh(ActiveSymbol,ConfirmTF,1), ll=iLow(ActiveSymbol,ConfirmTF,1);
   double body=MathAbs(lc-lo), rng=lh-ll;
   if(rng>0) {
      if(pending.isBuy  && body<rng*0.4 && (lc-ll)>rng*0.55) return true;
      if(!pending.isBuy && body<rng*0.4 && (lh-lc)>rng*0.55) return true;
   }
   return false;
}

//════════════════════════════════════════════════════════════════════
//  M1 ENTRY TRIGGER
//════════════════════════════════════════════════════════════════════

bool M1Triggered()
{
   double o1=iOpen(ActiveSymbol,ExecutionTF,2), c1=iClose(ActiveSymbol,ExecutionTF,2);
   double o2=iOpen(ActiveSymbol,ExecutionTF,1), c2=iClose(ActiveSymbol,ExecutionTF,1);
   double h2=iHigh(ActiveSymbol,ExecutionTF,1), l2=iLow(ActiveSymbol,ExecutionTF,1);
   double minBody = 30.0 * GetPoint();

   bool result;
   if(pending.isBuy) {
      bool engulf = (c1<o1) && (c2>o2) && (c2>o1) && (o2<c1) && (c2-o2)>=minBody;
      bool disp   = (c2>o2) && (c2-o2)>=minBody*1.5 && l2<=pending.zoneBottom*1.001;
      result = engulf || disp;
   } else {
      bool engulf = (c1>o1) && (c2<o2) && (c2<o1) && (o2>c1) && (o2-c2)>=minBody;
      bool disp   = (c2<o2) && (o2-c2)>=minBody*1.5 && h2>=pending.zoneTop*0.999;
      result = engulf || disp;
   }

   if(!result || !RequireStricterEntryValidation) return result;

   double zoneRange = pending.zoneTop - pending.zoneBottom;
   if(zoneRange <= 0) return result;

   if(pending.isBuy) {
      // Require the trigger candle to close deeper into the buy zone.
      if(c2 > pending.zoneBottom + zoneRange * 0.35) return false;
   } else {
      // Require the trigger candle to close deeper into the sell zone.
      if(c2 < pending.zoneTop - zoneRange * 0.35) return false;
   }
   return true;
}

//════════════════════════════════════════════════════════════════════
//  TRADE MANAGEMENT — BE + trailing
//════════════════════════════════════════════════════════════════════

void ManageOpenTrades()
{
   double pt = GetPoint();
   if(CloseTradesAtAsiaStart) ClosePositionsAtAsiaStart();
   for(int p=PositionsTotal()-1; p>=0; p--) {
      if(!posInfo.SelectByIndex(p)) continue;
      if(posInfo.Symbol()!=ActiveSymbol||posInfo.Magic()!=MagicNumber) continue;
      ulong  ticket = posInfo.Ticket();
      double open   = posInfo.PriceOpen();
      double curSL  = posInfo.StopLoss();
      double curTP  = posInfo.TakeProfit();
      double curPx  = posInfo.PriceCurrent();
      bool   isBuy  = (posInfo.PositionType()==POSITION_TYPE_BUY);
      double slDist = MathAbs(open-curSL);
      int    idx    = FindTradeIdx(ticket);

      if(UseBreakeven && idx>=0 && !managedTrades[idx].beMoved) {
         bool trig = isBuy?(curPx-open>=slDist*BreakevenTriggerRR):(open-curPx>=slDist*BreakevenTriggerRR);
         if(trig) {
            double nsl = isBuy?open+pt:open-pt;
            if(trade.PositionModify(ticket,nsl,curTP)) managedTrades[idx].beMoved=true;
         }
      }

      // ── TP ladder: partial close at TP1, partial close at TP2, ride to TP3 ──
      if(idx>=0 && managedTrades[idx].useLadder) {
         double curVol = posInfo.Volume();

         if(!managedTrades[idx].tp1Done && managedTrades[idx].tp1>0) {
            bool hitTP1 = isBuy ? (curPx>=managedTrades[idx].tp1) : (curPx<=managedTrades[idx].tp1);
            if(hitTP1) {
               double closeVol = NormaliseVolume(managedTrades[idx].initialVolume * NEE_TP1_Partial);
               closeVol = MathMin(closeVol, curVol);
               if(closeVol>0 && trade.PositionClosePartial(ticket, closeVol)) {
                  managedTrades[idx].tp1Done = true;
                  if(NEE_JournalVerbose) Print("NEE | TP1 hit — closed ", DoubleToString(closeVol,2),
                     " lots @ ", DoubleToString(curPx,(int)SymbolInfoInteger(ActiveSymbol,SYMBOL_DIGITS)));

                  // ── Move SL to breakeven immediately on TP1 hit ──────────────
                  // This locks in a risk-free runner towards TP2 and TP3.
                  // Overrides the generic breakeven trigger — no need to wait for
                  // the 1:1 RR tick if TP1 (a real liquidity level) is already hit.
                  if(!managedTrades[idx].beMoved) {
                     double bePx = isBuy ? open + pt : open - pt;
                     // Only move if the new SL is an improvement over the current one
                     bool slImproves = isBuy ? (bePx > curSL) : (curSL==0 || bePx < curSL);
                     if(slImproves && trade.PositionModify(ticket, bePx, curTP)) {
                        managedTrades[idx].beMoved = true;
                        if(NEE_JournalVerbose) Print("NEE | SL moved to breakeven @ ",
                           DoubleToString(bePx,(int)SymbolInfoInteger(ActiveSymbol,SYMBOL_DIGITS)),
                           " after TP1 hit");
                     }
                  }
               }
            }
         }
         else if(managedTrades[idx].tp1Done && !managedTrades[idx].tp2Done && managedTrades[idx].tp2>0) {
            bool hitTP2 = isBuy ? (curPx>=managedTrades[idx].tp2) : (curPx<=managedTrades[idx].tp2);
            if(hitTP2) {
               double closeVol = NormaliseVolume(curVol * NEE_TP2_Partial);
               closeVol = MathMin(closeVol, curVol);
               if(closeVol>0 && trade.PositionClosePartial(ticket, closeVol)) {
                  managedTrades[idx].tp2Done = true;
                  if(NEE_JournalVerbose) Print("NEE | TP2 hit — closed ", DoubleToString(closeVol,2),
                     " lots @ ", DoubleToString(curPx,(int)SymbolInfoInteger(ActiveSymbol,SYMBOL_DIGITS)));
               }
            }
         }
         // TP3 is already set as the position's broker-side TakeProfit, so the
         // remaining runner closes automatically when price reaches it.
      }

      if(UseTrailingStop) {
         double tr=RT_TrailingStopPoints*pt, nsl=isBuy?curPx-tr:curPx+tr;
         bool ok=isBuy?(nsl>curSL+pt):(curSL==0||nsl<curSL-pt);
         if(ok) trade.PositionModify(ticket,nsl,curTP);
      }
   }
   // Clean closed trades — and track closed P&L for protection
   for(int i=ArraySize(managedTrades)-1;i>=0;i--)
      if(!PositionSelectByTicket(managedTrades[i].ticket)){
         // Trade is now closed — check history to get the realised P&L
         if(HistorySelectByPosition(managedTrades[i].ticket)) {
            double closedProfit = 0;
            for(int d=0; d<HistoryDealsTotal(); d++) {
               ulong dTicket = HistoryDealGetTicket(d);
               if(HistoryDealGetInteger(dTicket,DEAL_ENTRY)==DEAL_ENTRY_OUT ||
                  HistoryDealGetInteger(dTicket,DEAL_ENTRY)==DEAL_ENTRY_OUT_BY) {
                  closedProfit += HistoryDealGetDouble(dTicket, DEAL_PROFIT)
                                + HistoryDealGetDouble(dTicket, DEAL_SWAP)
                                + HistoryDealGetDouble(dTicket, DEAL_COMMISSION);
               }
            }
            DailyClosedPnL += closedProfit;
            if(closedProfit < 0)
               ConsecutiveLosses++;
            else if(closedProfit > 0)
               ConsecutiveLosses = 0;   // win resets streak
            DashboardDirty = true;
         }
         for(int j=i;j<ArraySize(managedTrades)-1;j++) managedTrades[j]=managedTrades[j+1];
         ArrayResize(managedTrades,ArraySize(managedTrades)-1);
      }
}

int FindTradeIdx(ulong t)
{ for(int i=0;i<ArraySize(managedTrades);i++) if(managedTrades[i].ticket==t) return i; return -1; }

//════════════════════════════════════════════════════════════════════
//  LIQUIDITY ENGINE
//════════════════════════════════════════════════════════════════════

void BuildLiquidityLevels()
{
   ArrayResize(liqLevels,0);
   if(UsePrevDayHL)  { AddLiq(iHigh(ActiveSymbol,PERIOD_D1,1),"PDH",true,ClrLiqBuyside);   AddLiq(iLow(ActiveSymbol,PERIOD_D1,1),"PDL",false,ClrLiqSellside);   }
   if(UsePrevWeekHL) { AddLiq(iHigh(ActiveSymbol,PERIOD_W1,1),"PWH",true,ClrLiqBuyside);   AddLiq(iLow(ActiveSymbol,PERIOD_W1,1),"PWL",false,ClrLiqSellside);   }
   if(UsePrevMonthHL){ AddLiq(iHigh(ActiveSymbol,PERIOD_MN1,1),"PMH",true,ClrLiqBuyside);  AddLiq(iLow(ActiveSymbol,PERIOD_MN1,1),"PML",false,ClrLiqSellside);  }
   if(UsePrevSessionHL) {
      double prevAsiaHigh = 0, prevAsiaLow = 0;
      if(GetPreviousAsiaRange(prevAsiaHigh, prevAsiaLow)) {
         AddLiq(prevAsiaHigh, "PAH", true, ClrLiqBuyside);
         AddLiq(prevAsiaLow,  "PAL", false, ClrLiqSellside);
      }
   }
   if(UseCurrentDayHighLow) {
      double hod = iHigh(ActiveSymbol, PERIOD_D1, 0);
      double lod = iLow(ActiveSymbol, PERIOD_D1, 0);
      if(hod>0) AddLiq(hod, "HOD", true, ClrLiqBuyside);
      if(lod>0) AddLiq(lod, "LOD", false, ClrLiqSellside);
   }
   AddLiq(iOpen(ActiveSymbol,PERIOD_D1,0),"DO",true,ClrNeutral);
   if(UseEqualHL) DetectEqualHL();
}

void AddLiq(double p,string l,bool bs,color c)
{ if(p<=0)return; int sz=ArraySize(liqLevels); ArrayResize(liqLevels,sz+1);
  liqLevels[sz].price=p; liqLevels[sz].label=l; liqLevels[sz].buyside=bs; liqLevels[sz].swept=false; liqLevels[sz].clr=c; }

void DetectEqualHL()
{
   double pt=GetPoint(),tol=RT_EQL_Tolerance*pt;
   int bars=MathMin(EQL_Lookback,iBars(ActiveSymbol,PERIOD_H1));
   for(int i=2;i<bars-2;i++){
      double h=iHigh(ActiveSymbol,PERIOD_H1,i),l=iLow(ActiveSymbol,PERIOD_H1,i);
      bool isH=(h>iHigh(ActiveSymbol,PERIOD_H1,i+1)&&h>iHigh(ActiveSymbol,PERIOD_H1,i+2)&&h>iHigh(ActiveSymbol,PERIOD_H1,i-1)&&h>iHigh(ActiveSymbol,PERIOD_H1,i-2));
      bool isL=(l<iLow(ActiveSymbol,PERIOD_H1,i+1)&&l<iLow(ActiveSymbol,PERIOD_H1,i+2)&&l<iLow(ActiveSymbol,PERIOD_H1,i-1)&&l<iLow(ActiveSymbol,PERIOD_H1,i-2));
      if(isH){for(int j=i+3;j<bars;j++){if(MathAbs(iHigh(ActiveSymbol,PERIOD_H1,j)-h)<=tol){AddLiq((h+iHigh(ActiveSymbol,PERIOD_H1,j))/2,"EQH",true,ClrLiqBuyside);break;}}}
      if(isL){for(int j=i+3;j<bars;j++){if(MathAbs(iLow(ActiveSymbol,PERIOD_H1,j)-l)<=tol) {AddLiq((l+iLow(ActiveSymbol,PERIOD_H1,j))/2,"EQL",false,ClrLiqSellside);break;}}}
   }
}

void UpdateLiquiditySweeps()
{
   double h=iHigh(ActiveSymbol,StructureTF,1),l=iLow(ActiveSymbol,StructureTF,1);
   for(int i=0;i<ArraySize(liqLevels);i++){
      if(liqLevels[i].swept) continue;
      if(liqLevels[i].buyside&&h>liqLevels[i].price)  liqLevels[i].swept=true;
      if(!liqLevels[i].buyside&&l<liqLevels[i].price) liqLevels[i].swept=true;
   }
}

bool LiquiditySwept(int dir)
{
   if(!RequireLiqSweep) return true;
   for(int i=0;i<ArraySize(liqLevels);i++){
      if(dir==1 &&!liqLevels[i].buyside&&liqLevels[i].swept) return true;
      if(dir==-1&&liqLevels[i].buyside &&liqLevels[i].swept) return true;
   }
   return false;
}

double GetLiquidityTP(int dir)
{
   double price=GetBid(), best=0, dist=DBL_MAX;
   for(int i=0;i<ArraySize(liqLevels);i++){
      if(liqLevels[i].swept) continue;
      if(dir==1 &&liqLevels[i].buyside &&liqLevels[i].price>price){double d=liqLevels[i].price-price;if(d<dist){dist=d;best=liqLevels[i].price;NearestTarget=liqLevels[i].label;}}
      if(dir==-1&&!liqLevels[i].buyside&&liqLevels[i].price<price){double d=price-liqLevels[i].price;if(d<dist){dist=d;best=liqLevels[i].price;NearestTarget=liqLevels[i].label;}}
   }
   return best;
}

// ── Nth nearest unswept opposing liquidity from entry ─────────────────────────
// dir +1 = buyside above entry (buy targets), -1 = sellside below (sell targets)
// rank 1 = nearest, 2 = second, 3 = third.  Returns 0 if not enough levels exist.
double GetNthLiquidityTP(int dir, double fromPrice, int rank)
{
   double found[];
   int    count = 0;
   for(int i = 0; i < ArraySize(liqLevels); i++) {
      if(liqLevels[i].swept) continue;
      if(dir == 1  && liqLevels[i].buyside  && liqLevels[i].price > fromPrice) {
         ArrayResize(found, count+1);
         found[count++] = liqLevels[i].price;
      }
      if(dir == -1 && !liqLevels[i].buyside && liqLevels[i].price < fromPrice) {
         ArrayResize(found, count+1);
         found[count++] = liqLevels[i].price;
      }
   }
   if(count < rank) return 0;
   // Sort by distance ascending (array is small; insertion sort)
   for(int a = 0; a < count-1; a++) {
      for(int b = a+1; b < count; b++) {
         if(MathAbs(found[b]-fromPrice) < MathAbs(found[a]-fromPrice))
            { double tmp=found[a]; found[a]=found[b]; found[b]=tmp; }
      }
   }
   return found[rank-1];
}

void DrawLiquidityLines()
{
   if(!DrawLiqLines) return;
   ObjectsDeleteAll(0,LPFX);
   for(int i=0;i<ArraySize(liqLevels);i++){
      string n=LPFX+liqLevels[i].label+"_"+IntegerToString(i);
      color c=liqLevels[i].swept?ClrInactive:liqLevels[i].clr;
      int s=liqLevels[i].swept?STYLE_DOT:STYLE_DASH;
      if(ObjectFind(0,n)<0) ObjectCreate(0,n,OBJ_HLINE,0,0,liqLevels[i].price);
      ObjectSetDouble(0,n,OBJPROP_PRICE,liqLevels[i].price);
      ObjectSetInteger(0,n,OBJPROP_COLOR,c); ObjectSetInteger(0,n,OBJPROP_STYLE,s);
      ObjectSetInteger(0,n,OBJPROP_WIDTH,1); ObjectSetString(0,n,OBJPROP_TEXT,liqLevels[i].label);
      ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
   }
   ChartRedraw();
}

//════════════════════════════════════════════════════════════════════
//  ASIA RANGE / FVG / OB / SESSION / BIAS / AMD
//════════════════════════════════════════════════════════════════════

void BuildAsiaRange()
{
   if(!UseAsiaRange) return;
   datetime tc2 = TimeCurrent();
   datetime td  = tc2 - (datetime)(tc2 % 86400);   // fast floor to today's server-day start
   if(AsiaRangeDate == td) return;

   double hi = -DBL_MAX, lo = DBL_MAX;
   int    bars = iBars(ActiveSymbol, PERIOD_M15);
   int    aS   = ToSrv(AsiaStartHour);   // e.g. 19:00 SAST -> broker hour
   int    aE   = ToSrv(AsiaEndHour);     // e.g. 06:00 SAST -> broker hour
   bool   wraps = (aS > aE);             // true for a real 19:00->06:00 session

   // "Today's" session start is yesterday evening when the session wraps
   // midnight (19:00 start, 06:00 end) — so the candles we need to scan span
   // from yesterday's date at aS through today's date at aE. We tag a bar as
   // belonging to "today's session" using the LOGICAL session date, not the
   // bar's own calendar date, so the 19:00-23:59 leg (which falls on
   // yesterday's calendar date) isn't silently dropped.
   for(int i = 0; i < bars; i++) {
      datetime barTime = iTime(ActiveSymbol, PERIOD_M15, i);
      MqlDateTime b; TimeToStruct(barTime, b);   // needed for b.hour (session gate)
      datetime bd = barTime - (datetime)(barTime % 86400); // fast: floor to start of this server day

      bool inAsia;
      datetime sessionDate;   // which "today" this bar's session-hour belongs to

      if(wraps) {
         // Evening leg (hour >= aS) belongs to the session that ENDS tomorrow,
         // i.e. its session date is "bar's date + 1 day".
         if(b.hour >= aS) { inAsia = true; sessionDate = bd + 86400; }
         // Morning leg (hour < aE) belongs to the session that started YESTERDAY,
         // i.e. its session date is the bar's own date.
         else if(b.hour < aE) { inAsia = true; sessionDate = bd; }
         else { inAsia = false; sessionDate = 0; }
      } else if(aS < aE) {
         inAsia = (b.hour >= aS && b.hour < aE);
         sessionDate = bd;
      } else {
         inAsia = false; sessionDate = 0;   // invalid — start == end
      }

      if(inAsia && sessionDate == td) {
         double h = iHigh(ActiveSymbol, PERIOD_M15, i);
         double l = iLow(ActiveSymbol,  PERIOD_M15, i);
         if(h > hi) hi = h;
         if(l < lo) lo = l;
      }
   }

   if(hi > -DBL_MAX && lo < DBL_MAX) {
      // ── Clamp against the previous day's daily candle ────────────────
      // MT5 can have trouble drawing/anchoring an object that spans across
      // a day boundary cleanly, so if the true session extreme falls outside
      // (lower/higher than) the previous daily candle's range, fall back to
      // the previous day's daily high/low for that side — this keeps the
      // box anchored to levels that exist cleanly within yesterday's candle.
      double prevDayHigh = iHigh(ActiveSymbol, PERIOD_D1, 1);
      double prevDayLow  = iLow(ActiveSymbol,  PERIOD_D1, 1);

      if(prevDayLow > 0 && lo < prevDayLow)   lo = prevDayLow;
      if(prevDayHigh > 0 && hi > prevDayHigh) hi = prevDayHigh;

      AsiaHigh      = hi;
      AsiaLow       = lo;
      AsiaRangeDate = td;
      Print("Asia Range: H=", DoubleToString(AsiaHigh, _Digits),
            " L=", DoubleToString(AsiaLow, _Digits),
            " (", AsiaStartHour, ":00–", AsiaEndHour, ":00 SAST)");
   }
}

bool GetAsiaSessionDate(datetime when, datetime &sessionDate)
{
   MqlDateTime t; TimeToStruct(when, t);
   int aS = ToSrv(AsiaStartHour);
   int aE = ToSrv(AsiaEndHour);
   bool wraps = (aS > aE);
   datetime td = when - (datetime)(when % 86400);

   if(wraps) {
      if(t.hour >= aS) {
         sessionDate = td + 86400;
         return true;
      }
      if(t.hour < aE) {
         sessionDate = td;
         return true;
      }
      sessionDate = td;
      return false;
   }

   if(aS < aE && t.hour >= aS && t.hour < aE) {
      sessionDate = td;
      return true;
   }

   sessionDate = td;
   return false;
}

bool GetPreviousAsiaRange(double &high, double &low)
{
   high = 0; low = 0;
   datetime currentSessionDate;
   GetAsiaSessionDate(TimeCurrent(), currentSessionDate);
   datetime previousSessionDate = currentSessionDate - 86400;

   int aS   = ToSrv(AsiaStartHour);
   int aE   = ToSrv(AsiaEndHour);
   bool wraps = (aS > aE);

   int bars = iBars(ActiveSymbol, PERIOD_M15);
   for(int i = 0; i < bars; i++) {
      datetime barTime = iTime(ActiveSymbol, PERIOD_M15, i);
      MqlDateTime b; TimeToStruct(barTime, b);
      datetime bd = barTime - (datetime)(barTime % 86400);
      bool inAsia = false;
      datetime barSessionDate = 0;

      if(wraps) {
         if(b.hour >= aS) { inAsia = true; barSessionDate = bd + 86400; }
         else if(b.hour < aE) { inAsia = true; barSessionDate = bd; }
      } else if(aS < aE) {
         inAsia = (b.hour >= aS && b.hour < aE);
         barSessionDate = bd;
      }

      if(!inAsia || barSessionDate != previousSessionDate) continue;
      double h = iHigh(ActiveSymbol, PERIOD_M15, i);
      double l = iLow(ActiveSymbol, PERIOD_M15, i);
      if(h > high) high = h;
      if(l < low)  low = l;
   }
   return (high > 0 && low > 0);
}

bool ZoneHasSessionConfluence(double zoneTop, double zoneBottom)
{
   if(!RequireSessionConfluence) return true;
   double pt = GetPoint();
   double tol = RT_ZoneTolerance * pt;

   double prevAsiaHigh = 0, prevAsiaLow = 0;
   if(UsePrevSessionHL && GetPreviousAsiaRange(prevAsiaHigh, prevAsiaLow)) {
      if(prevAsiaHigh > 0 && (prevAsiaHigh >= zoneBottom - tol && prevAsiaHigh <= zoneTop + tol)) return true;
      if(prevAsiaLow  > 0 && (prevAsiaLow  >= zoneBottom - tol && prevAsiaLow  <= zoneTop + tol)) return true;
      if(prevAsiaHigh > 0 && (MathAbs(prevAsiaHigh - zoneTop) <= tol || MathAbs(prevAsiaHigh - zoneBottom) <= tol)) return true;
      if(prevAsiaLow  > 0 && (MathAbs(prevAsiaLow  - zoneTop) <= tol || MathAbs(prevAsiaLow  - zoneBottom) <= tol)) return true;
   }

   if(UseCurrentDayHighLow) {
      double hod = iHigh(ActiveSymbol, PERIOD_D1, 0);
      double lod = iLow(ActiveSymbol, PERIOD_D1, 0);
      if(hod > 0 && (hod >= zoneBottom - tol && hod <= zoneTop + tol)) return true;
      if(lod > 0 && (lod >= zoneBottom - tol && lod <= zoneTop + tol)) return true;
      if(hod > 0 && (MathAbs(hod - zoneTop) <= tol || MathAbs(hod - zoneBottom) <= tol)) return true;
      if(lod > 0 && (MathAbs(lod - zoneTop) <= tol || MathAbs(lod - zoneBottom) <= tol)) return true;
   }

   return false;
}

bool OTEOverlapsAsiaRange()
{
   if(!RequireOTEOverlapAsia) return true;
   if(AsiaHigh <= 0 || AsiaLow <= 0) return true;
   if(nee.ote705 <= 0 || nee.ote79 <= 0) return false;
   return !(nee.ote79 < AsiaLow || nee.ote705 > AsiaHigh);
}

bool SilverBulletConfirm(bool isBuy, string &reason, bool hasOte)
{
   if(!UseICTSilverBullet) {
      SilverBulletStatus = "Disabled";
      return true;
   }
   if(SilverBullet_RequireMMModel) {
      if(!UseMMModel) {
         reason = "Silver Bullet requires UseMMModel";
         SilverBulletStatus = reason;
         return false;
      }
      if(isBuy && !mmModel.buyModelActive) {
         reason = "Silver Bullet blocked: no MM Buy model";
         SilverBulletStatus = reason;
         return false;
      }
      if(!isBuy && !mmModel.sellModelActive) {
         reason = "Silver Bullet blocked: no MM Sell model";
         SilverBulletStatus = reason;
         return false;
      }
   }
   if(SilverBullet_RequireAsiaOverlap && hasOte) {
      if(!UseAsiaRange) {
         reason = "Silver Bullet requires UseAsiaRange";
         SilverBulletStatus = reason;
         return false;
      }
      if(AsiaHigh <= 0 || AsiaLow <= 0) {
         reason = "Silver Bullet blocked: no Asia range";
         SilverBulletStatus = reason;
         return false;
      }
      if(nee.ote705 <= 0 || nee.ote79 <= 0) {
         reason = "Silver Bullet blocked: no OTE computed";
         SilverBulletStatus = reason;
         return false;
      }
      if(nee.ote79 < AsiaLow || nee.ote705 > AsiaHigh) {
         reason = "Silver Bullet blocked: OTE not overlapping Asia";
         SilverBulletStatus = reason;
         return false;
      }
   }
   SilverBulletStatus = "OK";
   return true;
}

void ClosePositionsAtAsiaStart()
{
   datetime currentSessionDate;
   if(!GetAsiaSessionDate(TimeCurrent(), currentSessionDate)) return;
   if(currentSessionDate == LastAsiaCloseDate) return;

   int closed = 0;
   for(int p = PositionsTotal() - 1; p >= 0; p--) {
      if(!posInfo.SelectByIndex(p)) continue;
      if(posInfo.Symbol() != ActiveSymbol || posInfo.Magic() != MagicNumber) continue;
      ulong ticket = posInfo.Ticket();
      if(trade.PositionClose(ticket)) {
         closed++;
      }
   }

   if(nee.active && nee.stage == NEE_ORDER_PLACED && nee.pendingTicket > 0) {
      if(OrderSelect(nee.pendingTicket)) {
         trade.OrderDelete(nee.pendingTicket);
      }
      NEE_Reset("Asia start close");
   }

   if(closed > 0) {
      Print("MMN: Asia session started — closed ", closed, " EA positions.");
      DashboardDirty = true;
   }
   LastAsiaCloseDate = currentSessionDate;
}

void DetectFVGs()
{
   ArrayResize(fvgZones,0);
   double pt=GetPoint(),minSz=RT_FVG_MinSize*pt;
   for(int i=1;i<=RT_FVGLookback;i++){
      double h1=iHigh(ActiveSymbol,StructureTF,i+1),l1=iLow(ActiveSymbol,StructureTF,i+1);
      double h3=iHigh(ActiveSymbol,StructureTF,i-1),l3=iLow(ActiveSymbol,StructureTF,i-1);
      datetime ft=iTime(ActiveSymbol,StructureTF,i-1);
      if(l3>h1&&(l3-h1)>=minSz){FVG_Zone z;z.top=l3;z.bottom=h1;z.bullish=true; z.mitigated=false;z.formedAt=ft;int sz=ArraySize(fvgZones);ArrayResize(fvgZones,sz+1);fvgZones[sz]=z;}
      if(h3<l1&&(l1-h3)>=minSz){FVG_Zone z;z.top=l1;z.bottom=h3;z.bullish=false;z.mitigated=false;z.formedAt=ft;int sz=ArraySize(fvgZones);ArrayResize(fvgZones,sz+1);fvgZones[sz]=z;}
   }
   // Mark FVGs that price has already traded through (mitigated = fully filled)
   double lastClose = iClose(ActiveSymbol, StructureTF, 1);
   for(int i=0; i<ArraySize(fvgZones); i++) {
      if(fvgZones[i].bullish  && lastClose < fvgZones[i].bottom) fvgZones[i].mitigated = true;
      if(!fvgZones[i].bullish && lastClose > fvgZones[i].top)    fvgZones[i].mitigated = true;
   }
}

void DetectOrderBlocks()
{
   ArrayResize(obZones,0);
   for(int i=1;i<=RT_OBLookback;i++){
      double o=iOpen(ActiveSymbol,StructureTF,i),c=iClose(ActiveSymbol,StructureTF,i);
      double h=iHigh(ActiveSymbol,StructureTF,i),l=iLow(ActiveSymbol,StructureTF,i);
      datetime ft=iTime(ActiveSymbol,StructureTF,i);
      bool bOB=(c<o)&&(iClose(ActiveSymbol,StructureTF,i-1)>h);
      bool sOB=(c>o)&&(iClose(ActiveSymbol,StructureTF,i-1)<l);
      if(bOB){OB_Zone z;z.top=h;z.bottom=l;z.bullish=true; z.mitigated=false;z.formedAt=ft;int sz=ArraySize(obZones);ArrayResize(obZones,sz+1);obZones[sz]=z;}
      if(sOB){OB_Zone z;z.top=h;z.bottom=l;z.bullish=false;z.mitigated=false;z.formedAt=ft;int sz=ArraySize(obZones);ArrayResize(obZones,sz+1);obZones[sz]=z;}
   }
   // Mark OBs that price has traded back into and closed through (mitigated)
   double lastClose = iClose(ActiveSymbol, StructureTF, 1);
   for(int i=0; i<ArraySize(obZones); i++) {
      if(obZones[i].bullish  && lastClose < obZones[i].bottom) obZones[i].mitigated = true;
      if(!obZones[i].bullish && lastClose > obZones[i].top)    obZones[i].mitigated = true;
   }
}

bool IsInKillZone()
{
   MqlDateTime now; TimeToStruct(TimeCurrent(),now); int h=now.hour;
   if(UseLondonKZ    &&h>=ToSrv(LondonStartHour)  &&h<ToSrv(LondonEndHour))  return true;
   if(UseNYKZ        &&h>=ToSrv(NewYorkStartHour)  &&h<ToSrv(NewYorkEndHour)) return true;
   if(UseNYPMSession &&h>=ToSrv(NYPMStartHour)     &&h<ToSrv(NYPMEndHour))    return true;
   return false;
}

//════════════════════════════════════════════════════════════════════
//  NEW ENTRY ENGINE (NEE)
//  Liquidity Sweep → CISD → MSS → Swing(H/L) → 70.5% OTE →
//  nearest valid OB (else FVG) → single Buy/Sell Limit →
//  monitor until filled / expired / invalidated.
//
//  Design notes (fixes requested):
//   • Exactly one resting pending order at a time (NEE_OneSetupAtATime).
//   • The swing used to derive OTE is captured ONCE and remembered —
//     it is never silently recomputed mid-setup like ComputeOTE() does
//     every bar, so the OTE zone a setup was built on stays fixed.
//   • OTE is computed once per setup, not re-derived at every check.
//   • OB/FVG candidates are ranked by distance to the 70.5% level, not
//     just "first one found".
//   • Pending order is monitored every tick (NEE_MonitorPendingOrder),
//     not just on M1 close, so fast retracements aren't missed.
//   • Cancels automatically if MSS is invalidated, or after
//     NEE_PendingExpiryBars StructureTF candles with no fill.
//════════════════════════════════════════════════════════════════════

void NEE_Journal(string msg)
{
   nee.journalNote = msg;
   if(NEE_JournalVerbose) Print("NEE | ", msg);
   DashboardDirty = true;
}

void NEE_Reset(string reasonTag)
{
   // If a pending order is live, cancel it on the broker side too.
   if(nee.active && nee.stage==NEE_ORDER_PLACED && nee.pendingTicket>0) {
      if(OrderSelect(nee.pendingTicket)) trade.OrderDelete(nee.pendingTicket);
   }
   nee.active        = false;
   nee.isBuy          = false;
   nee.stage          = NEE_IDLE;
   nee.swingHigh      = 0; nee.swingLow = 0;
   nee.swingHighTime  = 0; nee.swingLowTime = 0;
   nee.ote705         = 0; nee.ote79 = 0;
   nee.zoneIsValid    = false;
   nee.entry          = 0;   // pre-computed MSS Retest entry price
   nee.entryPrice     = 0; nee.sl = 0; nee.tp = 0;
   nee.pendingTicket  = 0;
   nee.createdAt      = 0;
   nee.orderPlacedBar = 0;
   nee.journalNote    = "Idle (" + reasonTag + ")";
   ObjectsDeleteAll(0, NPFX);
}

// ── Step 1: Liquidity Sweep ─────────────────────────────────────────
// dir=1 -> sellside swept (bullish bias), dir=-1 -> buyside swept (bearish bias)
bool NEE_SweepDir(int dir) { return LiquiditySwept(dir); }

// ── Main sequential state machine — called once per new StructureTF bar ──
void NEE_Step(bool inKillZone)
{
   if(!RT_UseNEE) return;
   CheckProtection();
   if(TradingHalted) { ExecStatus = "HALTED: " + HaltReason; return; }

   // One setup at a time: if a setup is already active, don't start another.
   if(NEE_OneSetupAtATime && nee.active) {
      // Still allow the MSS-invalidation check to run on the active setup.
      NEE_CheckInvalidation();
      return;
   }

   if(!inKillZone) { ExecStatus = "NEE: Outside Kill Zone"; return; }

   // ── 1. Liquidity Sweep ──────────────────────────────────────────
   bool sweptSell = NEE_SweepDir(1);   // sellside swept -> look for BUY
   bool sweptBuy  = NEE_SweepDir(-1);  // buyside swept  -> look for SELL

   if(!sweptSell && !sweptBuy) { ExecStatus = "NEE: Awaiting liquidity sweep"; return; }

   // ── 2. CISD Confirmed ───────────────────────────────────────────
   bool cisdBull = CISDConfirmed(true);
   bool cisdBear = CISDConfirmed(false);

   bool wantBuy  = sweptSell && cisdBull;
   bool wantSell = sweptBuy  && cisdBear;

   if(!wantBuy && !wantSell) {
      ExecStatus = sweptSell ? "NEE: Swept lows — await Bull CISD"
                 : "NEE: Swept highs — await Bear CISD";
      return;
   }
   {  // CISD journal with bias context
      int    h4J = GetHTFBias();
      int    d1J = GetDailyBias();
      string dir = wantBuy ? "Bullish" : "Bearish";
      NEE_Journal(StringFormat(
         "%s CISD confirmed | %s | %s",
         dir, BiasString(h4J, d1J), CISDAssessment(wantBuy, h4J, d1J)));
   }

   // ── 3. MSS Confirmed ────────────────────────────────────────────
   bool mssBull = MSSConfirmed(true);
   bool mssBear = MSSConfirmed(false);
   if(wantBuy  && !mssBull) { ExecStatus = "NEE: Bull CISD set — await Bull MSS"; return; }
   if(wantSell && !mssBear) { ExecStatus = "NEE: Bear CISD set — await Bear MSS"; return; }

   bool isBuy = wantBuy;
   {  // MSS journal with bias context
      int    h4J = GetHTFBias();
      int    d1J = GetDailyBias();
      string dir = isBuy ? "Bullish" : "Bearish";
      NEE_Journal(StringFormat(
         "%s MSS detected | %s | %s",
         dir, BiasString(h4J, d1J), MSSAssessment(isBuy, h4J, d1J)));
   }

   // ── Bias alignment gate ───────────────────────────────────────
   // Check AFTER MSS (so alerts still fire and journal is complete)
   // but BEFORE zone selection or order placement.
   {
      string biasReason;
      if(!BiasAlignedForTrade(isBuy, biasReason)) {
         ExecStatus = biasReason;
         NEE_Journal("TRADE BLOCKED: " + biasReason);
         DashboardDirty = true;
         return;
      }
   }

   // ── 4. Silver Bullet confirmation ─────────────────────────────────
   {
      string sbReason;
      if(!SilverBulletConfirm(isBuy, sbReason, !RT_MSSRetestMode)) {
         ExecStatus = sbReason;
         NEE_Journal("TRADE BLOCKED: " + sbReason);
         DashboardDirty = true;
         return;
      }
   }

   // ── 5/6. Zone selection: MSS Retest Mode or standard OTE path ────
   if(RT_MSSRetestMode) {
      // GOLD SCALP: place limit at MSS level / nearest FVG-OB at that level.
      // Skip the deep 70.5% OTE retracement entirely.
      if(!NEE_FindBestMSSRetestZone(isBuy)) {
         ExecStatus = "NEE: MSSRetest — could not find entry zone";
         return;
      }
      NEE_Journal(StringFormat("MSSRetest: entry=%.5f zone=[%.5f-%.5f]",
                  nee.entry, nee.zone.bottom, nee.zone.top));
   } else {
      // STANDARD PATH: 70.5% OTE + nearest OB/FVG within OTE zone
      if(!NEE_ComputeSwingAndOTE(isBuy)) {
         ExecStatus = "NEE: Could not establish swing for OTE";
         return;
      }
      if(!NEE_RankAndSelectZone(isBuy)) {
         ExecStatus = "NEE: No OB or FVG near OTE — waiting";
         NEE_Journal(StringFormat("OTE = %s | no OB/FVG yet — waiting",
                     DoubleToString(nee.ote705,(int)SymbolInfoInteger(ActiveSymbol,SYMBOL_DIGITS))));
         return;
      }
   }

   // ── 6. Place Buy Limit / Sell Limit ──────────────────────────────
   NEE_PlaceOrder(isBuy);
}

//════════════════════════════════════════════════════════════════════
//  MSS RETEST ENTRY (GOLD SCALP OPTIMISATION)
//  After CISD+MSS, Gold rarely retraces to the deep OTE (70.5-79%).
//  Instead it retests the MSS break level or the CISD close.
//  This function selects the best entry zone at that shallow retest:
//
//  Priority 1 — FVG or OB whose edge touches the MSS level (best)
//  Priority 2 — Raw MSS break level + small buffer (structure only)
//  Priority 3 — CISD close level (deeper fallback retest)
//
//  Returns true and fills nee.zone if a usable zone is found.
//  Also sets nee.swingHigh/swingLow for SL placement.
//════════════════════════════════════════════════════════════════════
bool NEE_FindBestMSSRetestZone(bool isBuy)
{
   double pt     = GetPoint();
   double radius = RT_MSSFVGRadius * pt;
   double buf    = RT_MSSRetestBuffer * pt;

   // ── 1. Anchor: MSS break level ───────────────────────────────
   double mssLevel = isBuy ? mssState.bullBreakLevel : mssState.bearBreakLevel;
   if(mssLevel <= 0) {
      NEE_Journal("MSSRetest: no valid MSS level — falling back to OTE");
      return false;
   }

   // ── Swing high/low for SL (look back RT_OTESwingLookback bars) ─
   int bars = MathMin(RT_OTESwingLookback, iBars(ActiveSymbol, StructureTF)-1);
   double swHi = -DBL_MAX, swLo = DBL_MAX;
   for(int i = 1; i < bars; i++) {
      double h = iHigh(ActiveSymbol, StructureTF, i);
      double l = iLow (ActiveSymbol, StructureTF, i);
      if(h > swHi) swHi = h;
      if(l < swLo) swLo = l;
   }
   nee.swingHigh = (swHi > -DBL_MAX) ? swHi : mssLevel + radius;
   nee.swingLow  = (swLo <  DBL_MAX) ? swLo : mssLevel - radius;

   // ── 2. Look for FVG / OB overlapping the MSS level ──────────
   // FVG_Zone / OB_Zone fields: top, bottom, bullish, mitigated, formedAt
   // NEE_Candidate fields:      top, bottom, isOB, distToOTE
   // Structs are incompatible — copy fields manually; no direct assignment.
   if(RT_PreferFVGatMSS) {

      // ── FVG scan ─────────────────────────────────────────────
      datetime fvgCutoff = iTime(ActiveSymbol, StructureTF,
                                 MathMin(RT_NEE_FVGLookback, iBars(ActiveSymbol,StructureTF)-1));
      for(int i = 0; i < ArraySize(fvgZones); i++) {
         if(fvgZones[i].mitigated)            continue;
         if(fvgZones[i].bullish != isBuy)     continue;
         if(fvgZones[i].formedAt < fvgCutoff) continue;
         double fTop = fvgZones[i].top;
         double fBot = fvgZones[i].bottom;
         bool near = isBuy  ? (fBot <= mssLevel + radius && fTop >= mssLevel - radius)
                             : (fTop >= mssLevel - radius && fBot <= mssLevel + radius);
         if(!near) continue;
         NEE_Candidate cand;
         cand.top       = fTop;
         cand.bottom    = fBot;
         cand.isOB      = false;
         cand.distToOTE = MathAbs((fTop + fBot) / 2.0 - mssLevel);
         nee.zone        = cand;
         nee.zoneIsValid = true;
         nee.entry       = isBuy ? fTop : fBot;
         NEE_Journal(StringFormat(
            "MSSRetest: FVG @ %.5f-%.5f overlaps MSS %.5f — entry %.5f",
            fBot, fTop, mssLevel, nee.entry));
         return true;
      }

      // ── OB scan ──────────────────────────────────────────────
      datetime obCutoff = iTime(ActiveSymbol, StructureTF,
                                MathMin(RT_NEE_OBLookback, iBars(ActiveSymbol,StructureTF)-1));
      for(int i = 0; i < ArraySize(obZones); i++) {
         if(obZones[i].mitigated)            continue;
         if(obZones[i].bullish != isBuy)     continue;
         if(obZones[i].formedAt < obCutoff)  continue;
         double oTop = obZones[i].top;
         double oBot = obZones[i].bottom;
         bool near = isBuy  ? (oBot <= mssLevel + radius && oTop >= mssLevel - radius)
                             : (oTop >= mssLevel - radius && oBot <= mssLevel + radius);
         if(!near) continue;
         NEE_Candidate cand;
         cand.top       = oTop;
         cand.bottom    = oBot;
         cand.isOB      = true;
         cand.distToOTE = MathAbs((oTop + oBot) / 2.0 - mssLevel);
         nee.zone        = cand;
         nee.zoneIsValid = true;
         nee.entry       = isBuy ? oTop : oBot;
         NEE_Journal(StringFormat(
            "MSSRetest: OB @ %.5f-%.5f overlaps MSS %.5f — entry %.5f",
            oBot, oTop, mssLevel, nee.entry));
         return true;
      }
   }

   // ── 3. Fallback A: raw MSS break level + buffer ──────────────
   double synTop, synBot;
   if(isBuy) { synBot = mssLevel - buf; synTop = mssLevel + buf * 2; }
   else       { synTop = mssLevel + buf; synBot = mssLevel - buf * 2; }
   NEE_Candidate synCand;
   synCand.top       = synTop;
   synCand.bottom    = synBot;
   synCand.isOB      = false;
   synCand.distToOTE = 0;
   nee.zone        = synCand;
   nee.zoneIsValid = true;
   nee.entry       = isBuy ? synTop : synBot;

   // ── 4. Fallback B: CISD close as deeper retest entry ─────────
   if(cisdState.valid) {
      double cisd = cisdState.cisdClose;
      bool cisdDeeper = isBuy  ? (cisd < mssLevel && cisd > nee.swingLow)
                                : (cisd > mssLevel && cisd < nee.swingHigh);
      if(cisdDeeper) {
         nee.entry = cisd;
         NEE_Journal(StringFormat(
            "MSSRetest: CISD close %.5f used as fallback entry (MSS=%.5f)",
            cisd, mssLevel));
      } else {
         NEE_Journal(StringFormat(
            "MSSRetest: raw MSS level %.5f used (no FVG/OB within %d pts)",
            mssLevel, RT_MSSFVGRadius));
      }
   }
   return true;
}

// ── Capture the swing used for this setup and lock in the 70.5% OTE ──
bool NEE_ComputeSwingAndOTE(bool isBuy)
{
   int bars = MathMin(RT_OTESwingLookback, iBars(ActiveSymbol, StructureTF)-1);
   if(bars < 4) return false;

   if(isBuy) {
      // For a genuine bullish setup the SWING HIGH happens first (older),
      // then price sweeps DOWN to take out a low (more recent). So once we
      // find the swept low, the matching swing high must be searched in the
      // OLDER bars (larger index), not the more-recent ones.
      double swingLo = DBL_MAX; int loIdx = -1;
      for(int i=1; i<bars; i++) {
         double l = iLow(ActiveSymbol, StructureTF, i);
         if(l < swingLo) { swingLo=l; loIdx=i; }
      }
      double swingHi = -DBL_MAX; int hiIdx=-1;
      for(int i=loIdx+1; i<bars; i++) {
         double h = iHigh(ActiveSymbol, StructureTF, i);
         if(h > swingHi) { swingHi=h; hiIdx=i; }
      }
      if(loIdx<0 || hiIdx<0 || swingHi<=swingLo) return false;

      double range = swingHi - swingLo;
      nee.swingHigh     = swingHi;
      nee.swingLow      = swingLo;
      nee.swingHighTime = iTime(ActiveSymbol, StructureTF, hiIdx);
      nee.swingLowTime  = iTime(ActiveSymbol, StructureTF, loIdx);
      nee.ote705 = swingHi - range * OTE_FibLow;    // 70.5% retrace from high
      nee.ote79  = swingHi - range * OTE_FibHigh;   // 79% retrace from high
      // ote705 should be the LOWER of the two bounds for a buy zone; normalise order
      if(nee.ote705 > nee.ote79) { double t=nee.ote705; nee.ote705=nee.ote79; nee.ote79=t; }
   } else {
      // For a genuine bearish setup the SWING LOW happens first (older),
      // then price sweeps UP to take out a high (more recent). So once we
      // find the swept high, the matching swing low must be searched in the
      // OLDER bars (larger index), not the more-recent ones.
      double swingHi = -DBL_MAX; int hiIdx = -1;
      for(int i=1; i<bars; i++) {
         double h = iHigh(ActiveSymbol, StructureTF, i);
         if(h > swingHi) { swingHi=h; hiIdx=i; }
      }
      double swingLo = DBL_MAX; int loIdx=-1;
      for(int i=hiIdx+1; i<bars; i++) {
         double l = iLow(ActiveSymbol, StructureTF, i);
         if(l < swingLo) { swingLo=l; loIdx=i; }
      }
      if(hiIdx<0 || loIdx<0 || swingHi<=swingLo) return false;

      double range = swingHi - swingLo;
      nee.swingHigh     = swingHi;
      nee.swingLow      = swingLo;
      nee.swingHighTime = iTime(ActiveSymbol, StructureTF, hiIdx);
      nee.swingLowTime  = iTime(ActiveSymbol, StructureTF, loIdx);
      nee.ote705 = swingLo + range * OTE_FibLow;    // 70.5% retrace from low
      nee.ote79  = swingLo + range * OTE_FibHigh;   // 79% retrace from low
      if(nee.ote705 > nee.ote79) { double t=nee.ote705; nee.ote705=nee.ote79; nee.ote79=t; }
   }

   if(RequireOTEOverlapAsia && !OTEOverlapsAsiaRange()) {
      NEE_Journal("OTE rejected — no overlap with Asia range");
      return false;
   }

   nee.active = true;
   nee.isBuy  = isBuy;
   nee.stage  = NEE_OTE_READY;
   nee.createdAt = TimeCurrent();

   int digs = (int)SymbolInfoInteger(ActiveSymbol, SYMBOL_DIGITS);
   NEE_Journal(StringFormat("OTE = %s  (swing %s -> %s)",
               DoubleToString(nee.ote705, digs),
               DoubleToString(nee.swingLow, digs),
               DoubleToString(nee.swingHigh, digs)));
   OTEStatus = StringFormat("%s NEE OTE 70.5%%-79%%  %s - %s",
               isBuy?"BULL":"BEAR",
               DoubleToString(nee.ote705,digs), DoubleToString(nee.ote79,digs));
   return true;
}

// ── Rank OB/FVG candidates by distance to the 70.5% OTE level, pick the best ──
bool NEE_RankAndSelectZone(bool isBuy)
{
   NEE_Candidate best = {};
   bool found = false;
   double bestDist = DBL_MAX;

   // 1. Order Blocks first — only consider zones formed within the most
   //    recent NEE_OB_Lookback StructureTF bars (keeps "nearest" meaningful
   //    and avoids matching a stale OB from far in the past).
   datetime obCutoff = iTime(ActiveSymbol, StructureTF, MathMin(RT_NEE_OBLookback, iBars(ActiveSymbol,StructureTF)-1));
   for(int i=0; i<ArraySize(obZones); i++) {
      if(obZones[i].bullish != isBuy) continue;
      if(obZones[i].mitigated) continue;
      if(obZones[i].formedAt > 0 && obZones[i].formedAt < obCutoff) continue;
      double mid = (obZones[i].top + obZones[i].bottom) / 2.0;
      double d   = MathAbs(mid - nee.ote705);
      if(d < bestDist) {
         bestDist = d; found = true;
         best.top=obZones[i].top; best.bottom=obZones[i].bottom;
         best.isOB=true; best.distToOTE=d;
      }
   }

   // 2. If no OB found, fall back to FVG — ranked the same way, within its
   //    own lookback window.
   if(!found) {
      datetime fvgCutoff = iTime(ActiveSymbol, StructureTF, MathMin(RT_NEE_FVGLookback, iBars(ActiveSymbol,StructureTF)-1));
      for(int i=0; i<ArraySize(fvgZones); i++) {
         if(fvgZones[i].bullish != isBuy) continue;
         if(fvgZones[i].mitigated) continue;
         if(fvgZones[i].formedAt > 0 && fvgZones[i].formedAt < fvgCutoff) continue;
         double mid = (fvgZones[i].top + fvgZones[i].bottom) / 2.0;
         double d   = MathAbs(mid - nee.ote705);
         if(d < bestDist) {
            bestDist = d; found = true;
            best.top=fvgZones[i].top; best.bottom=fvgZones[i].bottom;
            best.isOB=false; best.distToOTE=d;
         }
      }
   }

   if(!found) return false;

   if(RequireSessionConfluence && !ZoneHasSessionConfluence(best.top, best.bottom)) {
      NEE_Journal("NEE zone rejected — no session HL/HOD/LOD confluence");
      return false;
   }

   nee.zone        = best;
   nee.zoneIsValid = true;
   nee.stage       = NEE_ZONE_SELECTED;

   int digs = (int)SymbolInfoInteger(ActiveSymbol, SYMBOL_DIGITS);
   NEE_Journal(StringFormat("Nearest %s %s = %s",
               isBuy?"Bullish":"Bearish", best.isOB?"OB":"FVG",
               DoubleToString((best.top+best.bottom)/2.0, digs)));
   return true;
}

// ── Place the single Buy Limit / Sell Limit for this setup ──────────
// ── TP Ladder: TP1/TP2/TP3 as swing-extension levels beyond the old swing ──
// Convention (fib-retracement style, 0% = swing high for buys / swing low for
// sells, range = swingHigh-swingLow):
//   TP1 = old swing point + 1x range   (50% partial close)
//   TP2 = old swing point + 2x range   (50% of what remains, partial close)
//   TP3 = old swing point + 3x range   OR opposing liquidity if that lands
//         closer to entry than TP3 (within NEE_LiqAlignTolerance of the
//         TP3 distance) — whichever gives the cleaner final exit.
// A Gold/Forex floor distance is enforced on TP3 only, as a sanity minimum
// in case the swing range is unusually small (e.g. choppy low-volatility swing).
void NEE_ComputeTPLadder(bool isBuy, double entry, double slDist, double &tp1, double &tp2, double &tp3)
{
   // ══════════════════════════════════════════════════════════════════════════
   // ICT-REALISTIC TARGETING — liquidity levels are the primary draw-on-price.
   //
   // Priority per level:
   //   1. Nearest / 2nd / 3rd unswept opposing liquidity pool (PDH/PDL,
   //      EQH/EQL, PWH/PWL, PMH/PML, Daily Open) already tracked in liqLevels[].
   //   2. Swing-range extension (1×/2×/3× the measured move) when no liquidity
   //      level exists at that rank.
   // All three targets then get the instrument-specific minimum-distance floor
   // applied so a tight swing never produces a take-profit that's too close.
   // ══════════════════════════════════════════════════════════════════════════

   double pt    = GetPoint();
   int    dir   = isBuy ? 1 : -1;

   // ── Swing-extension fallback references ──────────────────────────────────
   double range     = nee.swingHigh - nee.swingLow;
   if(range <= 0) range = slDist;
   double basePoint = isBuy ? nee.swingHigh : nee.swingLow;

   // ── Step 1: Try to anchor each level to a real liquidity pool ───────────
   tp1 = GetNthLiquidityTP(dir, entry, 1);   // nearest unswept pool
   tp2 = GetNthLiquidityTP(dir, entry, 2);   // second-nearest
   tp3 = GetNthLiquidityTP(dir, entry, 3);   // third-nearest (weekly / monthly)

   // ── Step 2: Swing-extension fallback for any level with no liquidity ─────
   // Use the measured-move (swing range) projected beyond the swept extreme.
   // TP1 = 1× extension, TP2 = 2×, TP3 = 3×.
   if(tp1 <= 0) tp1 = basePoint + dir * range * 1.0;
   if(tp2 <= 0) tp2 = basePoint + dir * range * 2.0;
   if(tp3 <= 0) tp3 = basePoint + dir * range * 3.0;

   // ── Step 3: Enforce ordering — each level must be strictly beyond the last ─
   // If two liquidity pools fall at nearly the same price, push the further one
   // out to the next swing extension so the ladder is never collapsed.
   double minSep = slDist * 0.5;   // half an SL-distance is the minimum gap
   if(isBuy) {
      if(tp1 <= entry)         tp1 = entry + slDist;
      if(tp2 <= tp1 + minSep)  tp2 = tp1   + slDist;
      if(tp3 <= tp2 + minSep)  tp3 = tp2   + slDist;
   } else {
      if(tp1 >= entry)         tp1 = entry - slDist;
      if(tp2 >= tp1 - minSep)  tp2 = tp1   - slDist;
      if(tp3 >= tp2 - minSep)  tp3 = tp2   - slDist;
   }

   // ── Step 4: Instrument-specific minimum distance floor (all three TPs) ───
   // Prevents a tight swing from placing a TP that the broker won't accept or
   // that closes out too early on normal market noise.
   double floorDist;
   if(InstrumentType == "Gold" || InstrumentType == "Silver") {
      floorDist = Gold_TP_FloorPoints * pt;
   } else if(InstrumentType == "GBPUSD" || InstrumentType == "Forex") {
      floorDist = Forex_TP_FloorPips * 10.0 * pt;   // 1 pip = 10 pts on 5-digit
   } else {
      floorDist = slDist * NEE_FixedRR;
   }
   // Floor grows with each level so TP1 < TP2 < TP3 is always maintained
   if(MathAbs(tp1-entry) < floorDist * 0.5)
      tp1 = isBuy ? entry + floorDist * 0.5 : entry - floorDist * 0.5;
   if(MathAbs(tp2-entry) < floorDist)
      tp2 = isBuy ? entry + floorDist       : entry - floorDist;
   if(MathAbs(tp3-entry) < floorDist * 1.5)
      tp3 = isBuy ? entry + floorDist * 1.5 : entry - floorDist * 1.5;

   // Final sanity: re-enforce ordering after floor adjustments
   if(isBuy)  { if(tp2<=tp1) tp2=tp1+slDist*0.5; if(tp3<=tp2) tp3=tp2+slDist*0.5; }
   else       { if(tp2>=tp1) tp2=tp1-slDist*0.5; if(tp3>=tp2) tp3=tp2-slDist*0.5; }

   if(NEE_JournalVerbose)
      Print("NEE | TP Ladder — TP1:", DoubleToString(tp1,(int)SymbolInfoInteger(ActiveSymbol,SYMBOL_DIGITS)),
            "  TP2:", DoubleToString(tp2,(int)SymbolInfoInteger(ActiveSymbol,SYMBOL_DIGITS)),
            "  TP3:", DoubleToString(tp3,(int)SymbolInfoInteger(ActiveSymbol,SYMBOL_DIGITS)),
            "  (liq levels above/below: ", IntegerToString(ArraySize(liqLevels)), ")");
}

void NEE_PlaceOrder(bool isBuy)
{
   double pt   = GetPoint();
   int    digs = (int)SymbolInfoInteger(ActiveSymbol, SYMBOL_DIGITS);

   // Entry: MSS Retest Mode pre-computes nee.entry (MSS level / zone edge).
   // Standard mode: limit at the zone edge nearest to current price.
   double entry;
   if(RT_MSSRetestMode && nee.entry > 0)
      entry = NormalisePrice(nee.entry);
   else
      entry = NormalisePrice(isBuy ? nee.zone.top : nee.zone.bottom);

   // SL behind the remembered swing, with a small buffer
   double buf = NEE_SL_BufferPoints * pt;
   double sl  = isBuy ? (nee.swingLow  - buf) : (nee.swingHigh + buf);
   double slDist = MathAbs(entry - sl);

   // Guard: if swing == entry the SL distance is 0 — abort to avoid TP ladder collapse
   if(slDist < pt) {
      NEE_Journal("Order aborted: SL distance < 1 point — swing too close to zone");
      return;
   }

   double tp = 0, tp1 = 0, tp2 = 0, tp3 = 0;
   string tpNote = "";

   if(NEE_UseTPLadder) {
      NEE_ComputeTPLadder(isBuy, entry, slDist, tp1, tp2, tp3);
      tp = tp3;   // broker-side TP is the final target; TP1/TP2 are managed as partial closes
      tpNote = StringFormat("ladder TP1 %s / TP2 %s / TP3 %s",
               DoubleToString(tp1,digs), DoubleToString(tp2,digs), DoubleToString(tp3,digs));
   } else {
      // ── Legacy single-TP behaviour ─────────────────────────────────
      if(NEE_TPAtOpposingLiq) {
         double liqTP = GetLiquidityTP(isBuy ? 1 : -1);
         if(liqTP > 0) {
            double liqDist = isBuy ? (liqTP - entry) : (entry - liqTP);
            if(liqDist >= slDist) { tp = liqTP; tpNote = "opposing liquidity"; }
         }
      }
      if(tp == 0 && NEE_TPFixedRR) {
         tp = isBuy ? entry + slDist * NEE_FixedRR : entry - slDist * NEE_FixedRR;
         tpNote = StringFormat("fixed %.1fRR", NEE_FixedRR);
      }
      if(tp == 0) {
         double liqTP = GetLiquidityTP(isBuy ? 1 : -1);
         if(liqTP > 0) { tp = liqTP; tpNote = "nearest external liquidity (fallback)"; }
      }
   }

   sl = NormalisePrice(sl);
   if(tp > 0) tp = NormalisePrice(tp);
   ValidateSLTP(entry, isBuy, sl, tp);

   double lot = CalcPreciseLot(slDist);   // always live-calculated per RiskMode

   ENUM_ORDER_TYPE_FILLING fillModes[]; int fillCount=0;
   GetSupportedFillModes(fillModes, fillCount);
   trade.SetTypeFilling(fillModes[0]);
   trade.SetDeviationInPoints(RT_MaxSlippagePoints);

   bool ok = isBuy
      ? trade.BuyLimit (lot, entry, ActiveSymbol, sl, tp, ORDER_TIME_GTC, 0,
                        "NEE " + (nee.zone.isOB ? "OB" : "FVG"))
      : trade.SellLimit(lot, entry, ActiveSymbol, sl, tp, ORDER_TIME_GTC, 0,
                        "NEE " + (nee.zone.isOB ? "OB" : "FVG"));

   if(ok) {
      nee.entryPrice     = entry;
      nee.sl             = sl;
      nee.tp             = tp;
      nee.tp1            = tp1;
      nee.tp2            = tp2;
      nee.tp3            = tp3;
      nee.pendingTicket  = trade.ResultOrder();
      nee.stage          = NEE_ORDER_PLACED;
      nee.orderPlacedBar = iTime(ActiveSymbol, StructureTF, 0);
      ExecStatus = StringFormat("NEE: %s Limit placed @ %s",
                   isBuy?"Buy":"Sell", DoubleToString(entry,digs));
      NEE_Journal(StringFormat("%s Limit placed @ %s | SL %s | TP %s (%s)",
                  isBuy?"Buy":"Sell", DoubleToString(entry,digs),
                  DoubleToString(sl,digs),
                  tp>0?DoubleToString(tp,digs):"none", tpNote));
      NEE_Journal("Waiting for retracement...");
      DashboardDirty = true;
   } else {
      NEE_Journal(StringFormat("Order failed: %s", trade.ResultRetcodeDescription()));
      // Setup stays active so it can retry next bar rather than silently dying;
      // if MSS/zone later invalidates, NEE_CheckInvalidation/NEE_Reset will clear it.
   }
}

// ── Invalidate the active setup if the MSS that produced it no longer holds ──
void NEE_CheckInvalidation()
{
   if(!NEE_CancelOnMSSInvalid || !nee.active) return;
   bool stillValid = nee.isBuy ? mssState.bullMSS : mssState.bearMSS;
   if(!stillValid) {
      NEE_Journal("MSS invalidated — setup cancelled");
      NEE_Reset("MSS invalidated");
   }
}

// ── Per-tick monitor: detects fill, expiry-by-candles, and invalidation ──
// Runs every tick so a fast wick into the limit price is never missed
// between StructureTF bar closes (fixes "execution only checked on M1 scan").
void NEE_MonitorPendingOrder()
{
   if(!RT_UseNEE || !nee.active) return;

   // Invalidation check applies at every stage once a setup is active
   NEE_CheckInvalidation();
   if(!nee.active) return;   // may have just been reset above

   if(nee.stage != NEE_ORDER_PLACED) return;

   // 1. Has it expired (no fill within X StructureTF candles)?
   datetime cutoffBar = iTime(ActiveSymbol, StructureTF, RT_NEEPendingExpiry);
   if(nee.orderPlacedBar < cutoffBar) {
      if(nee.pendingTicket>0 && OrderSelect(nee.pendingTicket)) trade.OrderDelete(nee.pendingTicket);
      NEE_Journal(StringFormat("Pending order expired after %d candles — cancelled", RT_NEEPendingExpiry));
      NEE_Reset("Pending expired");
      return;
   }

   // 2. Is the pending order still resting, or has it been filled/removed?
   if(nee.pendingTicket>0 && !OrderSelect(nee.pendingTicket)) {
      // No longer in the orders list — either filled into a position or cancelled/rejected elsewhere.
      // Search open positions for our magic number to find the filled trade's ticket.
      ulong filledTicket = 0;
      for(int pi = PositionsTotal()-1; pi >= 0; pi--) {
         if(!posInfo.SelectByIndex(pi)) continue;
         if(posInfo.Symbol() != ActiveSymbol || posInfo.Magic() != MagicNumber) continue;
         filledTicket = posInfo.Ticket();
         break;   // take the most recent one (positions are returned newest-first)
      }
      if(filledTicket > 0) {
         TradesToday++;
         LastEntryTime = TimeCurrent();
         LastSignal    = (nee.isBuy ? "▲ BUY (NEE) " : "▼ SELL (NEE) ") + (nee.zone.isOB?"OB":"FVG");
         NEE_Journal("Order filled — position open");
         ExecStatus    = "NEE: Filled @ " + DoubleToString(nee.entryPrice,(int)SymbolInfoInteger(ActiveSymbol,SYMBOL_DIGITS));

         TradeRecord r;
         r.ticket = filledTicket; r.beMoved=false;
         r.openPrice = nee.entryPrice; r.sl = nee.sl; r.tp = nee.tp;
         r.useLadder = NEE_UseTPLadder;
         r.isBuy     = nee.isBuy;
         r.tp1 = nee.tp1; r.tp2 = nee.tp2; r.tp3 = nee.tp3;
         r.tp1Done = false; r.tp2Done = false;
         if(posInfo.SelectByTicket(filledTicket))
            r.initialVolume = posInfo.Volume();
         else
            r.initialVolume = RT_LotSize;   // safe fallback; CalcPreciseLot result unavailable here
         int sz = ArraySize(managedTrades);
         ArrayResize(managedTrades, sz+1);
         managedTrades[sz] = r;

         NEE_Reset("Filled");
      } else {
         NEE_Journal("Pending order removed (cancelled/rejected) — resetting");
         NEE_Reset("Order gone");
      }
   }
}

int GetHTFBias()
{
   double c=iClose(ActiveSymbol,PERIOD_H4,1),sum=0;
   for(int i=1;i<=20;i++) sum+=iClose(ActiveSymbol,PERIOD_H4,i);
   return (c>sum/20.0)?1:(c<sum/20.0)?-1:0;
}

// Classic ICT daily bias: current price vs today's daily open.
// 1 = bullish (price above today's open), -1 = bearish, 0 = flat/unavailable.
int GetDailyBias()
{
   double dOpen = iOpen(ActiveSymbol, PERIOD_D1, 0);
   if(dOpen <= 0) return 0;
   double price = iClose(ActiveSymbol, StructureTF, 0);
   if(price > dOpen) return 1;
   if(price < dOpen) return -1;
   return 0;
}

int GetAMDPhase()
{
   double p=iClose(ActiveSymbol,StructureTF,0);
   if(AsiaHigh==0||AsiaLow==0) return 0;
   if(p>AsiaHigh) return -1;
   if(p<AsiaLow)  return  1;
   return 0;
}

//════════════════════════════════════════════════════════════════════
//  DASHBOARD
//════════════════════════════════════════════════════════════════════

void DrawDashboard()
{
   // ── Mode change: clear all panel objects to remove ghost items ────
   static bool prevMin = false;
   static bool firstDraw = true;
   if(firstDraw || prevMin != DashMinimized) {
      ObjectsDeleteAll(0, PFX);
      for(int i=0;i<CacheSlots;i++){CachedRowVal[i]="__UNINIT__";CachedRowClr[i]=clrNONE;}
      prevMin  = DashMinimized;
      firstDraw = false;
   }

   // ── Shared values computed once ───────────────────────────────────
   MqlDateTime srvT; TimeToStruct(TimeCurrent(), srvT);
   int    sastH  = (srvT.hour - BrokerOffsetFromSAST + 24) % 24;
   int    digs   = (int)SymbolInfoInteger(ActiveSymbol, SYMBOL_DIGITS);
   double bid    = GetBid();
   long   spread = GetSpread();
   int    hn     = srvT.hour;

   color titleClr = (InstrumentType=="Gold"||InstrumentType=="Silver")
                    ? C'255,200,50' : ClrTitle;
   color sprClr   = (spread > RT_MaxSpreadPoints) ? ClrBear : ClrBull;

   bool inL = UseLondonKZ    && hn>=ToSrv(LondonStartHour)   && hn<ToSrv(LondonEndHour);
   bool inN = UseNYKZ        && hn>=ToSrv(NewYorkStartHour)  && hn<ToSrv(NewYorkEndHour);
   bool inP = UseNYPMSession && hn>=ToSrv(NYPMStartHour)     && hn<ToSrv(NYPMEndHour);
   int  aS  = ToSrv(AsiaStartHour), aE = ToSrv(AsiaEndHour);
   bool inA = (aS<aE)?(hn>=aS&&hn<aE):(hn>=aS||hn<aE);
   bool inKZ = inL||inN||inP;

   string sessStr = inL?"● LONDON KZ":inN?"● NY AM KZ":
                    inP?"● NY PM KZ" :inA?"● ASIA 00-06":"— No Kill Zone";
   color  sessClr = inKZ?ClrActive:inA?C'100,150,255':ClrInactive;

   double openPnL = 0;
   for(int i=PositionsTotal()-1;i>=0;i--)
      if(posInfo.SelectByIndex(i) && posInfo.Magic()==MagicNumber)
         openPnL += posInfo.Profit();

   color exClr = (StringFind(ExecStatus,"✔")>=0)?ClrBull:
                 (StringFind(ExecStatus,"✘")>=0)?ClrBear:ClrNeutral;

   int x=DashX, y=DashY, w=380, lh=22, tx=x+w/2;

   // ════════════════════════════════════════════════════════════════
   //  MINIMISED — compact strip
   // ════════════════════════════════════════════════════════════════
   if(DashMinimized) {
      int mH = 30 + 8*lh + 10;
      DashBG(PFX+"BG", x, y, w, mH);
      DashLabel(PFX+"HDR","◈ MARKET MAKERS NIGHTMARE   ▲ Click to expand",
                x+8, y+7, titleClr, 9, false);
      ObjectSetInteger(0, PFX+"HDR", OBJPROP_SELECTABLE, true);
      DashHLineF(PFX+"HL0", x+4, y+26, w-8, ClrBorder);
      int ry=y+32;

      DashRow(PFX+"m1","Symbol",
              ActiveSymbol+"  "+RT_PresetName,              x,ry,w,titleClr);  ry+=lh;
      DashRow(PFX+"m2","Price  / Spread",
              DoubleToString(bid,digs)+"   "+IntegerToString(spread)+" pts",
              x,ry,w,sprClr);                                                   ry+=lh;
      DashRow(PFX+"m3","Session", sessStr,                  x,ry,w,sessClr);  ry+=lh;
      DashRow(PFX+"m4","Status",  ExecStatus,               x,ry,w,exClr);    ry+=lh;
      DashRow(PFX+"m5","Zones",
              pendingZoneCount>0
                ? IntegerToString(pendingZoneCount)+" watching"
                : pending.active?"1 setup active":"No setup",
              x,ry,w,pendingZoneCount>0?C'255,165,0':ClrInactive);             ry+=lh;
      DashRow(PFX+"m6","Signal",  LastSignal,               x,ry,w,ClrTitle); ry+=lh;
      DashRow(PFX+"m7","Trades",
              IntegerToString(TradesToday)+"/"+IntegerToString(RT_MaxTradesPerDay),
              x,ry,w,TradesToday>=RT_MaxTradesPerDay?ClrBear:ClrValue);            ry+=lh;
      DashRow(PFX+"m8","Open P&L",
              (openPnL>=0?"+":"")+DoubleToString(openPnL,2)+" USD",
              x,ry,w,openPnL>=0?ClrBull:ClrBear);
      ChartRedraw();
      return;
   }

   // ════════════════════════════════════════════════════════════════
   //  EXPANDED — full dashboard
   // ════════════════════════════════════════════════════════════════
   // Row count varies with ScalpMode/MSS-Retest/CISD conditionals.
   // Base total was 32 rows / 8 dividers; +1 row and +1 divider added below for the Engine toggle.
   int panelH = 30 + 33*lh + 9*11 + 34;
   DashBG(PFX+"BG", x, y, w, panelH);
   DashLabel(PFX+"HDR","◈  MARKET MAKERS NIGHTMARE  v3.42   ▼ Click to minimise",
             x+8, y+7, titleClr, 9, false);
   ObjectSetInteger(0, PFX+"HDR", OBJPROP_SELECTABLE, true);
   DashHLineF(PFX+"HL0", x+4, y+26, w-8, ClrBorder);
   int ry=y+32;

   //── ENGINE — click to switch live between NEE and Legacy ─────────
   string engVal = RT_UseNEE ? "● NEE      (tap to switch → Legacy)"
                              : "● LEGACY   (tap to switch → NEE)";
   color  engClr = RT_UseNEE ? ClrActive : C'255,165,0';
   DashRow(MODE_BTN,"Engine", engVal, x,ry,w,engClr); ry+=lh;
   ObjectSetInteger(0, MODE_BTN+"_L", OBJPROP_SELECTABLE, true);
   ObjectSetInteger(0, MODE_BTN+"_V", OBJPROP_SELECTABLE, true);
   DashHLineF(PFX+"HLeng", x+4, ry, w-8, C'30,36,58'); ry+=11;

   //── INSTRUMENT ──────────────────────────────────────────────────
   color presetClr = UseInstrumentPreset?ClrBull:ClrNeutral;
   string slStr    = UseATR_SL
      ? "ATR x"+DoubleToString(ATR_Multiplier,1)+" (dynamic)"
      : IntegerToString((int)RT_StopLossPoints)+" pts (fixed)";

   // ── Risk per trade — shown in money so it's immediately meaningful ──
   double slDistEst = UseATR_SL
      ? CalcATR_SL(StructureTF)
      : RT_StopLossPoints * GetPoint();
   double tickVal  = SymbolInfoDouble(ActiveSymbol, SYMBOL_TRADE_TICK_VALUE);
   double tickSize = SymbolInfoDouble(ActiveSymbol, SYMBOL_TRADE_TICK_SIZE);
   double estLot   = CalcPreciseLot(slDistEst);
   double estRisk  = (tickSize>0 && tickVal>0) ? (slDistEst/tickSize)*tickVal*estLot : 0;
   string riskModeStr = (RiskMode==RISK_PERCENT)
      ? StringFormat("%.1f%% of balance", RiskPercent)
      : (RiskMode==RISK_FIXED_AMOUNT)
         ? StringFormat("Fixed %.2f", RiskFixedAmount)
         : StringFormat("Fixed lot %.2f", FixedLotSize);
   string lotStr = StringFormat("%s  →  ~%.2f lot  ~%.2f per trade",
                                riskModeStr, estLot, estRisk);

   DashRow(PFX+"i1","Symbol",   ActiveSymbol+"  ("+InstrumentType+")",         x,ry,w,titleClr); ry+=lh;
   DashRow(PFX+"i2","Preset",   RT_PresetName,                                  x,ry,w,presetClr);ry+=lh;
   string scalpStr = ScalpMode
      ? StringFormat("ON  cap:%d  cd:%ds  swing:%d", RT_MaxTradesPerDay, RT_EntryCooldownSec, RT_OTESwingLookback)
      : "OFF";
   DashRow(PFX+"i2b","Scalp Mode",scalpStr,                                      x,ry,w,ScalpMode?ClrActive:ClrInactive); ry+=lh;
   if(ScalpMode) {
      string retestStr = RT_MSSRetestMode
         ? StringFormat("ON  buf:%dpt  r:%dpt  FVG%s",
                        RT_MSSRetestBuffer, RT_MSSFVGRadius,
                        RT_PreferFVGatMSS ? "✔" : "✘")
         : "OFF (OTE mode)";
      DashRow(PFX+"i2c","MSS Retest",retestStr,                                 x,ry,w,RT_MSSRetestMode?ClrBull:ClrInactive); ry+=lh;
   }
   DashRow(PFX+"i3","Price",    DoubleToString(bid,digs),                       x,ry,w,ClrValue); ry+=lh;
   DashRow(PFX+"i4","Spread",   IntegerToString(spread)+" pts  max:"+IntegerToString(RT_MaxSpreadPoints), x,ry,w,sprClr); ry+=lh;
   DashRow(PFX+"i5","SL Mode",  slStr,                                          x,ry,w,ClrNeutral);ry+=lh;
   DashRow(PFX+"sl_r","Risk/Trade",lotStr,                                       x,ry,w,ClrValue); ry+=lh;
   DashRow(PFX+"i6","Time",     StringFormat("%02d:%02d broker | %02d:%02d SAST",srvT.hour,srvT.min,sastH,srvT.min), x,ry,w,ClrNeutral); ry+=lh;

   // ── Protection status ─────────────────────────────────────────
   double bal = AccountInfoDouble(ACCOUNT_BALANCE);
   string pnlStr = StringFormat("%s%.2f today",
                                DailyClosedPnL >= 0 ? "+" : "", DailyClosedPnL);
   double limitUsed = 0;
   if(DailyLossLimitPct > 0 && DailyStartBalance > 0)
      limitUsed = MathAbs(MathMin(DailyClosedPnL, 0)) / (DailyStartBalance * DailyLossLimitPct / 100.0) * 100.0;
   else if(DailyLossLimitAmount > 0)
      limitUsed = MathAbs(MathMin(DailyClosedPnL, 0)) / DailyLossLimitAmount * 100.0;
   if(limitUsed > 0)
      pnlStr += StringFormat("  (%.0f%% of limit)", MathMin(limitUsed, 100));
   color pnlClr = TradingHalted ? ClrBear
                : DailyClosedPnL < 0 ? clrOrange
                : DailyClosedPnL > 0 ? ClrBull : ClrNeutral;
   DashRow(PFX+"p1_d","Day P&L",  pnlStr,                                        x,ry,w,pnlClr); ry+=lh;
   string streakStr = ConsecutiveLosses > 0
      ? StringFormat("%d SL hits in a row  (max %d)", ConsecutiveLosses, MaxConsecutiveLosses > 0 ? MaxConsecutiveLosses : 999)
      : "No losing streak";
   color streakClr = ConsecutiveLosses >= MaxConsecutiveLosses && MaxConsecutiveLosses > 0 ? ClrBear
                   : ConsecutiveLosses > 0 ? clrOrange : ClrBull;
   DashRow(PFX+"p2_s","Streak",   streakStr,                                     x,ry,w,streakClr); ry+=lh;
   if(TradingHalted) {
      DashRow(PFX+"sp_h","⛔ HALTED", HaltReason,                                x,ry,w,ClrBear); ry+=lh;
   }
   DashHLineF(PFX+"HL1",x+4,ry,w-8,C'30,36,58'); ry+=11;

   //── EXECUTION ───────────────────────────────────────────────────
   string zoneStr = pendingZoneCount>0
      ? IntegerToString(pendingZoneCount)+" zone(s) watching M1"
      : pending.active
         ? StringFormat("1 setup: %s  %.5f-%.5f",
                        pending.isBuy?"LONG":"SHORT",
                        pending.zoneBottom, pending.zoneTop)
         : "No active setup";
   color zoneClr  = pendingZoneCount>0?C'255,165,0':
                    pending.active?(pending.isBuy?ClrBull:ClrBear):ClrInactive;
   DashRow(PFX+"e1","Status",   ExecStatus,                  x,ry,w,exClr);    ry+=lh;
   DashRow(PFX+"e2","Zones",    zoneStr,                     x,ry,w,zoneClr);  ry+=lh;
   DashRow(PFX+"e3","Signal",   LastSignal,                  x,ry,w,ClrTitle); ry+=lh;
   DashRow(PFX+"e4","Trades",
           IntegerToString(TradesToday)+"/"+IntegerToString(RT_MaxTradesPerDay),
           x,ry,w,TradesToday>=RT_MaxTradesPerDay?ClrBear:ClrValue);               ry+=lh;
   DashRow(PFX+"e5","Open P&L",
           (openPnL>=0?"+":"")+DoubleToString(openPnL,2)+" USD",
           x,ry,w,openPnL>=0?ClrBull:ClrBear);                                 ry+=lh;
   DashHLineF(PFX+"HL2",x+4,ry,w-8,C'30,36,58'); ry+=11;

   //── SESSIONS ────────────────────────────────────────────────────
   DashRow(PFX+"kz","Kill Zone", sessStr,                                     x,ry,w,sessClr);    ry+=lh;
   DashRow(PFX+"sa","Asia",     "00:00-06:00 broker  "+(inA?"● ACTIVE":"○"),  x,ry,w,inA?C'100,150,255':ClrInactive); ry+=lh;
   DashRow(PFX+"sl","London",   StringFormat("%02d-%02d SAST  %s",LondonStartHour,LondonEndHour,inL?"● ACTIVE":"○"),   x,ry,w,inL?ClrActive:ClrInactive); ry+=lh;
   DashRow(PFX+"sn","NY AM",    StringFormat("%02d-%02d SAST  %s",NewYorkStartHour,NewYorkEndHour,inN?"● ACTIVE":"○"), x,ry,w,inN?ClrActive:ClrInactive); ry+=lh;
   DashRow(PFX+"sp","NY PM",    StringFormat("%02d-%02d SAST  %s",NYPMStartHour,NYPMEndHour,inP?"● ACTIVE":"○"),       x,ry,w,inP?ClrActive:ClrInactive); ry+=lh;
   DashHLineF(PFX+"HL3",x+4,ry,w-8,C'30,36,58'); ry+=11;

   //── ICT STRUCTURE ───────────────────────────────────────────────
   int    htfBias = GetHTFBias();
   int    dayBias = GetDailyBias();
   int    amd     = GetAMDPhase();
   string biasStr = (htfBias==1)?"▲ BULLISH":(htfBias==-1)?"▼ BEARISH":"— NEUTRAL";
   double dOpenRef= iOpen(ActiveSymbol, PERIOD_D1, 0);
   string dayBiasStr = (dOpenRef<=0) ? "Not available"
      : ((dayBias==1)?"▲ BULLISH":(dayBias==-1)?"▼ BEARISH":"— FLAT")
        +"  (open "+DoubleToString(dOpenRef,digs)+")";
   string amdStr  = (amd==1)?"BUY PHASE":(amd==-1)?"SELL PHASE":"INSIDE RANGE";
   string asiaStr = (AsiaHigh>0)
      ? DoubleToString(AsiaHigh,digs)+" / "+DoubleToString(AsiaLow,digs)
      : StringFormat("Building (%02d:00-%02d:00 SAST)", AsiaStartHour, AsiaEndHour);
   string judasStr;
   color  judasClr;
   if(!UseJudasSwing) { judasStr = "Disabled"; judasClr = ClrInactive; }
   else if(judas.confirmed && judas.lastSignalDate == iTime(ActiveSymbol, StructureTF, 0))
        { judasStr = StringFormat("%s %s (%s)", judas.bullish?"▲ Bullish":"▼ Bearish",
                     judas.sweptHigh?"swept high":"swept low", judas.sessionName);
          judasClr = judas.bullish?ClrBull:ClrBear; }
   else if(judas.active && judas.sweepSeen)
        { judasStr = StringFormat("Watching — swept %s (%s)", judas.sweptHigh?"high":"low", judas.sessionName);
          judasClr = C'255,165,0'; }
   else if(judas.active)
        { judasStr = "Watching session open (" + judas.sessionName + ")"; judasClr = ClrNeutral; }
   else { judasStr = "No signal"; judasClr = ClrInactive; }
   int bF=0,rF=0,bO=0,rO=0;
   for(int i=0;i<ArraySize(fvgZones);i++){if(fvgZones[i].bullish)bF++;else rF++;}
   for(int i=0;i<ArraySize(obZones);i++) {if(obZones[i].bullish) bO++;else rO++;}
   DashRow(PFX+"c1","H4 Bias",  biasStr,                                        x,ry,w,(htfBias==1)?ClrBull:(htfBias==-1)?ClrBear:ClrNeutral); ry+=lh;
   DashRow(PFX+"c1b","Daily Bias",dayBiasStr,                                   x,ry,w,(dayBias==1)?ClrBull:(dayBias==-1)?ClrBear:ClrNeutral); ry+=lh;

   // ── Trade permission row — the most important thing to see at a glance ──
   if(RequireBiasAlignment) {
      string buyReason, sellReason;
      bool canBuy  = BiasAlignedForTrade(true,  buyReason);
      bool canSell = BiasAlignedForTrade(false, sellReason);
      string permStr;
      color  permClr;
      if(canBuy && canSell) {
         // Neutral on both directions (both 0) — allowed but weak
         permStr = "▲▼ Both directions — no strong bias";
         permClr = ClrNeutral;
      } else if(canBuy) {
         permStr = "▲ BUY ONLY  (H4+1D bullish aligned)";
         permClr = ClrBull;
      } else if(canSell) {
         permStr = "▼ SELL ONLY  (H4+1D bearish aligned)";
         permClr = ClrBear;
      } else {
         // Conflicting biases — no direction permitted
         permStr = "⊘ NO TRADE  (H4 + 1D conflict)";
         permClr = clrOrange;
      }
      DashRow(PFX+"c1c","Trade OK",permStr,                                     x,ry,w,permClr); ry+=lh;
   } else {
      DashRow(PFX+"c1c_off","Trade OK","Filter OFF — all directions allowed",   x,ry,w,ClrInactive); ry+=lh;
   }

   // CISD alignment — shows how any confirmed CISD lines up with current bias
   if(cisdState.valid) {
      bool   cisdDir  = cisdState.bullCISD;
      string alignTag = BiasAlignTag(cisdDir, htfBias, dayBias);
      string alignFull= CISDAssessment(cisdDir, htfBias, dayBias);
      color  alignClr = (StringFind(alignTag,"ALIGNED")>=0) ? ClrBull
                      : (StringFind(alignTag,"COUNTER")>=0) ? ClrBear
                      : ClrNeutral;
      DashRow(PFX+"al_ca","CISD Align",alignTag+"  "+alignFull,                 x,ry,w,alignClr); ry+=lh;
   } else {
      DashRow(PFX+"al_cb","CISD Align","---",                                   x,ry,w,ClrInactive); ry+=lh;
   }
   DashRow(PFX+"c2","AMD Phase",amdStr,                                         x,ry,w,(amd==1)?ClrBull:(amd==-1)?ClrBear:ClrNeutral);         ry+=lh;
   DashRow(PFX+"c3","Asia H/L", asiaStr,                                        x,ry,w,ClrNeutral);   ry+=lh;
   DashRow(PFX+"c3b","Judas Swing",judasStr,                                    x,ry,w,judasClr);      ry+=lh;
   DashRow(PFX+"c4","FVGs / OBs",IntegerToString(bF)+"B "+IntegerToString(rF)+"S FVG  |  "+IntegerToString(bO)+"B "+IntegerToString(rO)+"S OB", x,ry,w,ClrValue); ry+=lh;
   DashHLineF(PFX+"HL4",x+4,ry,w-8,C'30,36,58'); ry+=11;

   //── OTE + MSS + CISD ────────────────────────────────────────────
   color  oteClr = currentOTE.valid?ClrOTE:ClrInactive;
   bool   inBuy  = PriceInOTE(true), inSell = PriceInOTE(false);
   string oteStr = currentOTE.valid
      ? DoubleToString(currentOTE.ote705,digs)+" – "+DoubleToString(currentOTE.ote79,digs)
        +"  "+(inBuy?"● BUY ZONE":inSell?"● SELL ZONE":"○ Outside")
      : "Not yet computed";
   bool   anyMSS = mssState.bullMSS||mssState.bearMSS;
   string mssStr = anyMSS?MSSStatus:"No MSS";
   string cisdStr= cisdState.valid?(cisdState.bullCISD?"▲ Bull CISD":"▼ Bear CISD"):"No CISD";
   bool   cB=CISDConfirmed(true), cS=CISDConfirmed(false);
   string gateStr= "CISD "+(cB?"▲✔":"▲✘")+" "+(cS?"▼✔":"▼✘")
                  +"  |  MSS "+(anyMSS?"✔":"✘");
   DashRow(PFX+"o1","OTE 62-79%",oteStr,  x,ry,w,inBuy?ClrBull:inSell?ClrBear:oteClr); ry+=lh;
   DashRow(PFX+"o2","MSS",        mssStr, x,ry,w,anyMSS?(mssState.bullMSS?ClrBull:ClrBear):ClrInactive); ry+=lh;
   DashRow(PFX+"o3","CISD",      cisdStr, x,ry,w,cisdState.valid?(cisdState.bullCISD?ClrCISDBull:ClrCISDBear):ClrInactive); ry+=lh;
   DashRow(PFX+"o4","Gates",     gateStr, x,ry,w,(cB||cS||anyMSS)?ClrBull:ClrInactive); ry+=lh;
   DashHLineF(PFX+"HL5",x+4,ry,w-8,C'30,36,58'); ry+=11;

   //── NEW ENTRY ENGINE (NEE) ──────────────────────────────────────
   if(NEE_ShowDashboard && RT_UseNEE) {
      int digsN = (int)SymbolInfoInteger(ActiveSymbol, SYMBOL_DIGITS);
      string neeStage;
      switch(nee.stage) {
         case NEE_IDLE:          neeStage = "Idle"; break;
         case NEE_SWEEP_DONE:    neeStage = "Sweep done"; break;
         case NEE_CISD_DONE:     neeStage = "CISD confirmed"; break;
         case NEE_MSS_DONE:      neeStage = "MSS confirmed"; break;
         case NEE_OTE_READY:     neeStage = "OTE ready"; break;
         case NEE_ZONE_SELECTED: neeStage = "Zone selected"; break;
         case NEE_ORDER_PLACED:  neeStage = "Order placed"; break;
         default:                neeStage = "---";
      }
      string neeOteStr = (nee.active && nee.ote705>0)
         ? DoubleToString(nee.ote705,digsN)+" – "+DoubleToString(nee.ote79,digsN)
         : "---";
      string neeOBStr  = (nee.zoneIsValid && nee.zone.isOB)
         ? DoubleToString((nee.zone.top+nee.zone.bottom)/2.0, digsN) : "---";
      string neeFVGStr = (nee.zoneIsValid && !nee.zone.isOB)
         ? DoubleToString((nee.zone.top+nee.zone.bottom)/2.0, digsN) : "---";
      string neeOrderPx = (nee.stage==NEE_ORDER_PLACED) ? DoubleToString(nee.entryPrice,digsN) : "---";
      string neePendStatus = nee.active
         ? (nee.isBuy?"▲ BUY ":"▼ SELL ") + neeStage
         : "No active setup";
      color  neeClr = !nee.active ? ClrInactive : (nee.isBuy?ClrBull:ClrBear);

      DashRow(NPFX+"n0","NEE Stage",   neeStage,      x,ry,w,neeClr); ry+=lh;
      DashRow(NPFX+"n1","NEE OTE",     neeOteStr,     x,ry,w,neeClr); ry+=lh;
      DashRow(NPFX+"n2","Selected OB", neeOBStr,      x,ry,w,neeClr); ry+=lh;
      DashRow(NPFX+"n3","Selected FVG",neeFVGStr,     x,ry,w,neeClr); ry+=lh;
      DashRow(NPFX+"n4","Pending Px",  neeOrderPx,    x,ry,w,neeClr); ry+=lh;
      DashRow(NPFX+"n5","Pending Status",neePendStatus,x,ry,w,neeClr); ry+=lh;
      if(NEE_UseTPLadder && nee.stage==NEE_ORDER_PLACED) {
         string ladderStr = StringFormat("%s / %s / %s",
            DoubleToString(nee.tp1,digsN), DoubleToString(nee.tp2,digsN), DoubleToString(nee.tp3,digsN));
         DashRow(NPFX+"n6","TP1/TP2/TP3", ladderStr,  x,ry,w,neeClr); ry+=lh;
      }
      DashHLineF(NPFX+"HL",x+4,ry,w-8,C'30,36,58'); ry+=11;
   }

   //── LIQUIDITY ───────────────────────────────────────────────────
   double nearBS=0,nearSS=0; string bsLbl="---",ssLbl="---";
   double dB=DBL_MAX,dS=DBL_MAX;
   for(int i=0;i<ArraySize(liqLevels);i++){
      if(liqLevels[i].swept) continue;
      double d=MathAbs(liqLevels[i].price-bid);
      if( liqLevels[i].buyside&&d<dB){dB=d;nearBS=liqLevels[i].price;bsLbl=liqLevels[i].label;}
      if(!liqLevels[i].buyside&&d<dS){dS=d;nearSS=liqLevels[i].price;ssLbl=liqLevels[i].label;}
   }
   bool ssSwept=LiquiditySwept(1), bsSwept=LiquiditySwept(-1);
   int  totLiq=ArraySize(liqLevels);
   int  sweptCnt=0; for(int i=0;i<totLiq;i++) if(liqLevels[i].swept) sweptCnt++;
   DashRow(PFX+"l1","Buyside",  (nearBS>0)?bsLbl+"  "+DoubleToString(nearBS,digs):"---",  x,ry,w,ClrLiqBuyside);  ry+=lh;
   DashRow(PFX+"l2","Sellside", (nearSS>0)?ssLbl+"  "+DoubleToString(nearSS,digs):"---",  x,ry,w,ClrLiqSellside); ry+=lh;
   DashRow(PFX+"l3","Swept",
           IntegerToString(sweptCnt)+"/"+IntegerToString(totLiq)
           +"   SS "+(ssSwept?"✔":"✘")+"  BS "+(bsSwept?"✔":"✘"),               x,ry,w,ClrNeutral);                ry+=lh;
   DashHLineF(PFX+"HL6",x+4,ry,w-8,C'30,36,58'); ry+=11;

   //── PREMIUM / DISCOUNT  +  MM MODEL ─────────────────────────────
   string pdStr  = !pdZone.valid ? "Not calculated" :
      (iClose(ActiveSymbol,StructureTF,0)>=pdZone.premiumLow)
      ? "PREMIUM zone — sell bias" : "DISCOUNT zone — buy bias";
   color  pdClr  = !pdZone.valid ? ClrInactive :
      (iClose(ActiveSymbol,StructureTF,0)>=pdZone.premiumLow) ? ClrBear : ClrBull;
   color  mmClr  = mmModel.buyModelActive?ClrBull:
                   mmModel.sellModelActive?ClrBear:ClrInactive;
   DashRow(PFX+"p1","P/D Zone", pdStr,         x,ry,w,pdClr);   ry+=lh;
   DashRow(PFX+"p2","MM Model", MMModelStatus, x,ry,w,mmClr);   ry+=lh;
   DashRow(PFX+"p2b","Silver Bullet", SilverBulletStatus, x,ry,w,
           (UseICTSilverBullet? (SilverBulletStatus=="OK"?ClrBull:ClrBear) : ClrInactive)); ry+=lh;
   DashHLineF(PFX+"HL7",x+4,ry,w-8,C'30,36,58'); ry+=11;

   //── LAST ALERT ──────────────────────────────────────────────────
   DashRow(PFX+"al_la","Last Alert", LastAlertText,x,ry,w,C'255,165,0');       ry+=lh;
   DashHLineF(PFX+"HL8",x+4,ry,w-8,ClrBorder); ry+=8;

   //── FOOTER ──────────────────────────────────────────────────────
   string ftrStr = inKZ?(inL?"● LONDON KILL ZONE":inN?"● NEW YORK AM KZ":"● NY PM KZ")
                      :"─  OUTSIDE KILL ZONE  ─";
   DashLabel(PFX+"FT", ftrStr, tx, ry, inKZ?ClrActive:ClrInactive, 9, true);

   ChartRedraw();
}


int CacheSlotFor(string id)
{
   int h = 0;
   for(int i=0;i<StringLen(id);i++)
      h = (h * 31 + (int)StringGetCharacter(id,i)) % CacheSlots;
   return MathAbs(h);
}

// DashBG — always updates size so background resizes on mode switch
void DashBG(string n, int x, int y, int w, int h)
{
   if(ObjectFind(0,n)<0) ObjectCreate(0,n,OBJ_RECTANGLE_LABEL,0,0,0);
   ObjectSetInteger(0,n,OBJPROP_XDISTANCE,   x);
   ObjectSetInteger(0,n,OBJPROP_YDISTANCE,   y);
   ObjectSetInteger(0,n,OBJPROP_XSIZE,       w);
   ObjectSetInteger(0,n,OBJPROP_YSIZE,       h);   // always set — key fix
   ObjectSetInteger(0,n,OBJPROP_BGCOLOR,     ClrBackground);
   ObjectSetInteger(0,n,OBJPROP_BORDER_COLOR,ClrBorder);
   ObjectSetInteger(0,n,OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0,n,OBJPROP_CORNER,      CORNER_LEFT_UPPER);
   ObjectSetInteger(0,n,OBJPROP_BACK,        false);
   ObjectSetInteger(0,n,OBJPROP_SELECTABLE,  false);
}

// DashHLineF — always updates position so dividers don't ghost
void DashHLineF(string n, int x, int y, int w, color c)
{
   if(ObjectFind(0,n)<0) ObjectCreate(0,n,OBJ_RECTANGLE_LABEL,0,0,0);
   ObjectSetInteger(0,n,OBJPROP_XDISTANCE,x);
   ObjectSetInteger(0,n,OBJPROP_YDISTANCE,y);   // always set — key fix
   ObjectSetInteger(0,n,OBJPROP_XSIZE,    w);
   ObjectSetInteger(0,n,OBJPROP_YSIZE,    1);
   ObjectSetInteger(0,n,OBJPROP_BGCOLOR,  c);
   ObjectSetInteger(0,n,OBJPROP_BORDER_TYPE,BORDER_FLAT);
   ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,n,OBJPROP_BACK,     false);
}

void DashRow(string id, string lbl, string val, int x, int y, int w, color vc)
{
   DashLabel(id+"_L", lbl, x+10,  y, ClrLabel, 8, false);
   if(CacheChartObjects) {
      int slot = CacheSlotFor(id);
      if(CachedRowVal[slot]==val && CachedRowClr[slot]==vc) return;
      CachedRowVal[slot] = val;
      CachedRowClr[slot] = vc;
   }
   DashRV(id+"_V", val, x+w-10, y, vc);
}

// DashHLine retained as alias for backwards compatibility
void DashHLine(string n,int x,int y,int w,color c)  { DashHLineF(n,x,y,w,c); }

void DashLabel(string n,string t,int x,int y,color c,int fs=9,bool ctr=false)
{
   bool exists = ObjectFind(0,n) >= 0;
   if(!exists) ObjectCreate(0,n,OBJ_LABEL,0,0,0);
   ObjectSetInteger(0,n,OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0,n,OBJPROP_YDISTANCE, y);   // always update position
   ObjectSetInteger(0,n,OBJPROP_FONTSIZE,  fs);
   ObjectSetString(0, n,OBJPROP_FONT,      "Consolas");
   ObjectSetInteger(0,n,OBJPROP_CORNER,    CORNER_LEFT_UPPER);
   ObjectSetInteger(0,n,OBJPROP_ANCHOR,    ctr?ANCHOR_UPPER:ANCHOR_LEFT_UPPER);
   ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,n,OBJPROP_BACK,      false);
   ObjectSetString(0, n,OBJPROP_TEXT,      t);
   ObjectSetInteger(0,n,OBJPROP_COLOR,     c);
}

void DashRV(string n,string t,int x,int y,color c)
{
   bool exists = ObjectFind(0,n) >= 0;
   if(!exists) ObjectCreate(0,n,OBJ_LABEL,0,0,0);
   ObjectSetInteger(0,n,OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0,n,OBJPROP_YDISTANCE, y);   // always update position
   ObjectSetInteger(0,n,OBJPROP_FONTSIZE,  8);
   ObjectSetString(0, n,OBJPROP_FONT,      "Consolas");
   ObjectSetInteger(0,n,OBJPROP_CORNER,    CORNER_LEFT_UPPER);
   ObjectSetInteger(0,n,OBJPROP_ANCHOR,    ANCHOR_RIGHT_UPPER);
   ObjectSetInteger(0,n,OBJPROP_SELECTABLE,false);
   ObjectSetInteger(0,n,OBJPROP_BACK,      false);
   ObjectSetString(0, n,OBJPROP_TEXT,      t);
   ObjectSetInteger(0,n,OBJPROP_COLOR,     c);
}
//+------------------------------------------------------------------+
