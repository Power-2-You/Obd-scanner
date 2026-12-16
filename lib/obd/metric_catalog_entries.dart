part of 'metric_catalog.dart';

// The catalogue's content. Wording rules: plain Australian English in the
// second person, jargon explained once, typical ranges hedged ("often",
// "for most cars"), never a diagnosis, and safety first when something looks
// wrong. Thresholds only where they are widely accepted; coolant limits match
// `HealthScore`, and battery voltage limits are built from
// `BatteryThresholds`, which the battery test and `HealthScore` judge by too.
//
// Entries are grouped by category; within a category, most useful first.

const List<MetricInfo> _metrics = [
  // ---------------------------------------------------------- driving --
  MetricInfo(
    key: 'speed',
    category: MetricCategory.driving,
    title: 'Vehicle speed',
    shortTitle: 'Speed',
    unit: 'km/h',
    decimals: 0,
    whatItIs:
        'How fast the car is travelling, from its own wheel or gearbox speed '
        'sensors – the same signal the speedo, cruise control and gearbox use.',
    typical:
        'Matches the speed you’re driving. It often reads a few km/h below the '
        'speedo on your dash, which is normal: speedos are set up to read '
        'slightly high, never low.',
    whenToWorry:
        'If it reads zero while you’re moving, or jumps about, a speed sensor '
        'may be faulty. That can also upset ABS, cruise control and gear '
        'changes, so have it checked.',
    relatedKeys: ['odometer', 'trip_avg_speed', 'trip_max_speed', 'rpm'],
  ),
  MetricInfo(
    key: 'odometer',
    category: MetricCategory.driving,
    title: 'Odometer',
    shortTitle: 'Odometer',
    unit: 'km',
    decimals: 1,
    whatItIs:
        'The total distance the car has travelled, as stored by its '
        'computers. Only some newer cars share it through the diagnostic port.',
    typical:
        'Should match the odometer on your dash, give or take a kilometre.',
    whenToWorry:
        'If it’s well off the dash reading, note both numbers and ask the '
        'dealer or a mechanic why. A mismatch can mean the instrument cluster '
        'has been replaced or the reading changed – worth knowing on a used '
        'car.',
    relatedKeys: ['speed', 'distance_since_clear', 'distance_with_mil'],
  ),

  // ----------------------------------------------------------- engine --
  MetricInfo(
    key: 'rpm',
    category: MetricCategory.engine,
    title: 'Engine speed',
    shortTitle: 'RPM',
    unit: 'rpm',
    decimals: 0,
    whatItIs:
        'How fast the engine is turning, in revolutions per minute (rpm) – '
        'the number on your tachometer.',
    typical:
        'Typically about 600–1,000 rpm at a warm idle, a little higher just '
        'after a cold start, and roughly 1,500–3,000 rpm when cruising.',
    whenToWorry:
        'An idle that hunts up and down, dips very low or stalls is worth '
        'having checked. Avoid holding the engine near the red zone on your '
        'tachometer, especially when it’s cold.',
    typicalMin: 600,
    typicalMax: 3000,
    dependsOnEngineRunning: true,
    relatedKeys: ['speed', 'engine_load', 'engine_power', 'trip_max_rpm'],
  ),
  MetricInfo(
    key: 'engine_load',
    category: MetricCategory.engine,
    title: 'Calculated engine load',
    shortTitle: 'Engine load',
    unit: '%',
    decimals: 0,
    whatItIs:
        'How hard the engine is working compared with the most it could do '
        'at its current speed. The engine computer works it out from '
        'airflow, so it’s an estimate rather than a measurement.',
    typical:
        'Often 15–40% at a warm idle, 20–50% when cruising, and close to '
        '100% at full throttle.',
    whenToWorry:
        'Rarely a worry on its own. A high load at idle with nothing switched '
        'on, or a car that feels flat while load stays low, is worth '
        'mentioning to a mechanic.',
    dependsOnEngineRunning: true,
    relatedKeys: ['absolute_load', 'throttle', 'rpm', 'maf'],
  ),
  MetricInfo(
    key: 'absolute_load',
    category: MetricCategory.engine,
    title: 'Absolute load value',
    shortTitle: 'Absolute load',
    unit: '%',
    decimals: 0,
    whatItIs:
        'Another measure of how hard the engine is working: the air drawn '
        'into each cylinder compared with a full cylinder of air at sea '
        'level. Unlike calculated load, it can go well above 100% on '
        'turbocharged engines.',
    typical:
        'Often 20–35% at idle and up to about 95% at full throttle without a '
        'turbo. Turbo engines can read 150% or more under boost.',
    whenToWorry:
        'There’s no single number to worry about. If the car feels down on '
        'power, note this along with boost and calculated load for your '
        'mechanic.',
    dependsOnEngineRunning: true,
    relatedKeys: ['engine_load', 'boost_pressure', 'maf'],
  ),
  MetricInfo(
    key: 'timing_advance',
    category: MetricCategory.engine,
    title: 'Ignition timing advance',
    shortTitle: 'Timing',
    unit: '°',
    decimals: 1,
    whatItIs:
        'How early each spark plug fires before its piston reaches the top '
        'of its stroke, in degrees of engine rotation. The computer adjusts '
        'it constantly for power and economy, and backs it off to stop knock '
        '(pinging).',
    typical:
        'Often roughly 5–20° at idle and 25–40° when cruising gently, '
        'dropping back under hard acceleration.',
    whenToWorry:
        'If it keeps dropping back under light load, especially with a '
        'pinging or rattling sound, the engine may be knocking. Use the fuel '
        'grade your owner’s manual recommends, and have it checked if it '
        'continues.',
    appliesTo: 'Petrol engines',
    dependsOnEngineRunning: true,
    relatedKeys: ['rpm', 'engine_load', 'intake_air_temp'],
  ),
  MetricInfo(
    key: 'run_time',
    category: MetricCategory.engine,
    title: 'Run time since engine start',
    shortTitle: 'Run time',
    unit: 's',
    decimals: 0,
    whatItIs:
        'How long the engine has been running since it was last started, '
        'counted by the engine computer.',
    typical:
        'Counts up from zero every time you start the engine. The count tops '
        'out at 65,535 seconds – about 18 hours.',
    whenToWorry:
        'Nothing to worry about on its own. It’s handy for judging warm-up: '
        'most engines take 5–15 minutes of driving to reach full temperature, '
        'so go gently until then.',
    dependsOnEngineRunning: true,
    relatedKeys: ['coolant_temp', 'oil_temp', 'trip_duration'],
  ),
  MetricInfo(
    key: 'demand_torque',
    category: MetricCategory.engine,
    title: 'Driver’s demand engine torque',
    shortTitle: 'Demand torque',
    unit: '%',
    decimals: 0,
    whatItIs:
        'How much torque you’re asking for with the accelerator, as a '
        'percentage of the engine’s reference torque. The engine computer '
        'then decides how much it can safely deliver.',
    typical:
        'Rises and falls with your right foot. Negative values mean you’re '
        'off the accelerator and the engine is helping slow the car (engine '
        'braking).',
    whenToWorry:
        'If actual torque stays well below this while you press the '
        'accelerator, the engine may be limiting power to protect itself. '
        'Check for fault codes, and have it looked at if it keeps happening.',
    dependsOnEngineRunning: true,
    relatedKeys: [
      'actual_torque',
      'engine_torque',
      'relative_pedal',
      'reference_torque',
    ],
  ),
  MetricInfo(
    key: 'actual_torque',
    category: MetricCategory.engine,
    title: 'Actual engine torque',
    shortTitle: 'Actual torque',
    unit: '%',
    decimals: 0,
    whatItIs:
        'The torque the engine computer works out the engine is producing, '
        'as a percentage of its reference torque. It’s calculated from '
        'airflow, fuel and timing – there’s no torque sensor.',
    typical:
        'Follows demand torque closely most of the time. Negative values mean '
        'engine braking: the wheels are turning the engine.',
    whenToWorry:
        'A big, lasting gap between demand and actual torque when you '
        'accelerate can mean the engine is limiting power or has a fault. '
        'Check for fault codes and mention it to your mechanic.',
    dependsOnEngineRunning: true,
    relatedKeys: [
      'demand_torque',
      'engine_torque',
      'engine_power',
      'reference_torque',
    ],
  ),
  MetricInfo(
    key: 'engine_torque',
    category: MetricCategory.engine,
    title: 'Engine torque',
    shortTitle: 'Torque',
    unit: 'Nm',
    decimals: 0,
    whatItIs:
        'The twisting force the engine is producing right now, in '
        'newton-metres (Nm). The app works it out from the engine computer’s '
        'own torque figures.',
    typical:
        'Close to zero at idle, rising as you accelerate. Peak torque is '
        'listed in your car’s specifications; this figure is at the engine, '
        'before the gearbox.',
    whenToWorry:
        'Treat it as a guide, not a dyno result. If it falls well short of '
        'your engine’s rated torque at full throttle, mention it to a '
        'mechanic along with any fault codes.',
    calculated: true,
    howCalculated:
        'Actual engine torque (%) × reference torque (Nm) ÷ 100, both '
        'reported by the engine computer. It’s the computer’s own estimate '
        'rather than a measurement, and on some engines it includes torque '
        'used to overcome internal friction, so it can read a little high. '
        'Not shown during engine braking.',
    dependsOnEngineRunning: true,
    relatedKeys: ['actual_torque', 'engine_power', 'reference_torque'],
  ),
  MetricInfo(
    key: 'engine_power',
    category: MetricCategory.engine,
    title: 'Engine power',
    shortTitle: 'Power',
    unit: 'kW',
    decimals: 0,
    whatItIs:
        'How much power the engine is producing right now, in kilowatts '
        '(kW). The app works it out from engine torque and engine speed.',
    typical:
        'A few kilowatts at idle, rising quickly as you accelerate. Your '
        'car’s rated power is the peak at full throttle and high revs.',
    whenToWorry:
        'Treat it as a guide – it’s only as good as the engine computer’s '
        'torque figure. If it falls well short of the rated power at full '
        'throttle, note it for your mechanic.',
    calculated: true,
    howCalculated:
        'Engine torque (Nm) × engine speed (rpm) ÷ 9,549. It depends on the '
        'engine computer’s torque figures, so it’s only shown when the '
        'vehicle reports actual and reference torque.',
    dependsOnEngineRunning: true,
    relatedKeys: ['engine_torque', 'rpm', 'actual_torque'],
  ),

  // ----------------------------------------------------- temperatures --
  MetricInfo(
    key: 'coolant_temp',
    category: MetricCategory.temperatures,
    title: 'Engine coolant temperature',
    shortTitle: 'Coolant',
    unit: '°C',
    decimals: 0,
    whatItIs:
        'The temperature of the liquid that cools the engine – the best '
        'single sign of whether it’s warmed up, or running too hot.',
    typical:
        'Typically 80–105°C for most cars once warm. It climbs steadily after '
        'a cold start and can creep up in slow traffic until the cooling fan '
        'comes on.',
    whenToWorry:
        'If it keeps climbing past about 110°C, pull over when it’s safe, '
        'switch off and let it cool. Never open a hot radiator cap – the '
        'coolant is under pressure and can scald. Check the level once cold.',
    typicalMin: 80,
    typicalMax: 105,
    cautionAbove: 110,
    alertAbove: 115,
    relatedKeys: ['oil_temp', 'run_time', 'ambient_temp'],
  ),
  MetricInfo(
    key: 'oil_temp',
    category: MetricCategory.temperatures,
    title: 'Engine oil temperature',
    shortTitle: 'Oil temp',
    unit: '°C',
    decimals: 0,
    whatItIs:
        'The temperature of the engine oil. Oil warms up more slowly than '
        'coolant, and it protects the engine best once it’s up to '
        'temperature.',
    typical:
        'Typically 90–120°C once fully warm, and higher when towing or '
        'driving hard in hot weather.',
    whenToWorry:
        'Above about 130°C is hotter than oil likes: ease off, especially when '
        'towing or climbing. Past about 140°C, stop when it’s safe and let it '
        'cool. If the oil pressure light comes on, stop and switch off '
        'straight away.',
    typicalMin: 90,
    typicalMax: 120,
    cautionAbove: 130,
    alertAbove: 140,
    relatedKeys: ['coolant_temp', 'engine_load'],
  ),
  MetricInfo(
    key: 'intake_air_temp',
    category: MetricCategory.temperatures,
    title: 'Intake air temperature',
    shortTitle: 'Intake air',
    unit: '°C',
    decimals: 0,
    whatItIs:
        'The temperature of the air going into the engine. Cooler air is '
        'denser, so the engine makes more power with it; the computer uses '
        'this reading to set fuel and timing.',
    typical:
        'Usually a little above the outside temperature when moving, and '
        'often 20–30°C above it after idling or in slow traffic as engine '
        'heat soaks in.',
    whenToWorry:
        'No fixed limit. If it reads far from the outside temperature on a '
        'cold engine – stuck at −40°C, say – the sensor or its wiring may be '
        'faulty and is worth checking.',
    relatedKeys: ['ambient_temp', 'timing_advance', 'maf'],
  ),
  MetricInfo(
    key: 'ambient_temp',
    category: MetricCategory.temperatures,
    title: 'Ambient air temperature',
    shortTitle: 'Ambient',
    unit: '°C',
    decimals: 0,
    whatItIs:
        'The outside air temperature, usually from the same sensor that '
        'shows the temperature on your dash.',
    typical:
        'Close to the weather outside. It can read high when parked in the '
        'sun or crawling in traffic, because of heat from the road and the '
        'engine.',
    whenToWorry:
        'Nothing to worry about on its own. A reading that’s stuck, or far '
        'from the real weather, suggests a faulty sensor – it can also throw '
        'off automatic climate control.',
    relatedKeys: ['intake_air_temp', 'coolant_temp'],
  ),
  MetricInfo(
    key: 'catalyst_temp_b1s1',
    category: MetricCategory.temperatures,
    title: 'Catalyst temperature, bank 1',
    shortTitle: 'Catalyst B1',
    unit: '°C',
    decimals: 0,
    whatItIs:
        'How hot the catalytic converter is – the part of the exhaust that '
        'cleans up harmful gases – on bank 1, the side of the engine with '
        'cylinder 1. Many cars calculate this rather than measure it.',
    typical:
        'Typically about 400–800°C once warm. It has to be hot to work, so it '
        'takes a few minutes after a cold start.',
    whenToWorry:
        'Readings that stay above about 900°C can mean misfiring or a rich '
        'mixture, which can damage the converter. If the check-engine light '
        'flashes, ease off and have it checked soon.',
    typicalMin: 400,
    typicalMax: 800,
    cautionAbove: 900,
    relatedKeys: ['catalyst_temp_b2s1', 'o2_b1s2_voltage', 'commanded_lambda'],
  ),
  MetricInfo(
    key: 'catalyst_temp_b2s1',
    category: MetricCategory.temperatures,
    title: 'Catalyst temperature, bank 2',
    shortTitle: 'Catalyst B2',
    unit: '°C',
    decimals: 0,
    whatItIs:
        'How hot the catalytic converter is on bank 2 – the second row of '
        'cylinders on a V6 or V8. Many cars calculate this rather than '
        'measure it.',
    typical:
        'Typically about 400–800°C once warm. It has to be hot to work, so it '
        'takes a few minutes after a cold start.',
    whenToWorry:
        'Readings that stay above about 900°C can mean misfiring or a rich '
        'mixture, which can damage the converter. If the check-engine light '
        'flashes, ease off and have it checked soon.',
    typicalMin: 400,
    typicalMax: 800,
    cautionAbove: 900,
    appliesTo: 'V6 and V8 engines',
    relatedKeys: ['catalyst_temp_b1s1', 'commanded_lambda'],
  ),

  // ------------------------------------------------------------- fuel --
  MetricInfo(
    key: 'fuel_level',
    category: MetricCategory.fuel,
    title: 'Fuel tank level',
    shortTitle: 'Fuel',
    unit: '%',
    decimals: 0,
    whatItIs:
        'How full the fuel tank is, from the same sender that drives your '
        'fuel gauge.',
    typical:
        'Reads like your fuel gauge. It can jump around on hills, corners and '
        'under braking as fuel sloshes in the tank.',
    whenToWorry:
        'Plan to fill up before it drops below about 10%. Regularly running '
        'very low makes the in-tank fuel pump work harder – it relies on fuel '
        'to keep cool – and can leave you stranded.',
    cautionBelow: 10,
    relatedKeys: ['fuel_rate', 'fuel_economy', 'trip_fuel_used'],
  ),
  MetricInfo(
    key: 'fuel_rate',
    category: MetricCategory.fuel,
    title: 'Engine fuel rate',
    shortTitle: 'Fuel rate',
    unit: 'L/h',
    decimals: 1,
    whatItIs:
        'How much fuel the engine is using right now, in litres per hour, '
        'worked out by the engine computer from how long the injectors open. '
        'Not every car reports it.',
    typical:
        'Often under 1 L/h at idle for a small car (more for bigger engines), '
        'around 4–10 L/h when cruising and much more under hard '
        'acceleration.',
    whenToWorry:
        'Compare it with your own car over time rather than a fixed number. '
        'An idle figure noticeably higher than usual can point to a fault such '
        'as a sticking thermostat or a faulty sensor.',
    dependsOnEngineRunning: true,
    relatedKeys: ['fuel_flow', 'fuel_economy', 'trip_fuel_used', 'maf'],
  ),
  MetricInfo(
    key: 'fuel_flow',
    category: MetricCategory.fuel,
    title: 'Fuel flow',
    shortTitle: 'Fuel flow',
    unit: 'L/h',
    decimals: 1,
    whatItIs:
        'How much fuel the engine is using right now, in litres per hour. The '
        'app uses the engine’s own fuel-rate reading when there is one, and '
        'otherwise estimates it from airflow on petrol engines.',
    typical:
        'Often under 1 L/h at idle for a small petrol engine, around 4–10 L/h '
        'when cruising, and much more under hard acceleration.',
    whenToWorry:
        'Best used to compare your own driving over time. Estimates from '
        'airflow can be several per cent out, so check them against your '
        'fill-ups before relying on them.',
    calculated: true,
    howCalculated:
        'When the engine reports its fuel rate, that figure is shown as is. '
        'Otherwise, on petrol engines only, it’s estimated: airflow (g/s) ÷ '
        '(14.7 × the engine’s target lambda, or 1 if not reported) ÷ 745 g '
        'per litre × 3,600. That assumes ordinary petrol. Diesels run with '
        'varying amounts of extra air, so airflow can’t be used for them.',
    dependsOnEngineRunning: true,
    relatedKeys: ['fuel_rate', 'maf', 'commanded_lambda', 'fuel_economy'],
  ),
  MetricInfo(
    key: 'fuel_economy',
    category: MetricCategory.fuel,
    title: 'Fuel economy',
    shortTitle: 'Economy',
    unit: 'L/100 km',
    decimals: 1,
    whatItIs:
        'How much fuel you’re using for the distance you’re covering right '
        'now, in litres per 100 km – the same measure as on fuel-economy '
        'labels. Lower is better.',
    typical:
        'Jumps around moment to moment: very high when pulling away, low when '
        'cruising or coasting. The trip average is a better guide to how your '
        'car is going.',
    whenToWorry:
        'If your usual trip average climbs by more than about 10–15% without '
        'a change in how or where you drive, it’s worth a check. Tyre '
        'pressures are an easy first step, then a service.',
    calculated: true,
    howCalculated:
        'Fuel flow (L/h) ÷ speed (km/h) × 100. Shown only at 5 km/h and '
        'above, because at a standstill the figure is meaningless. When fuel '
        'flow is estimated from airflow, this is an estimate too.',
    dependsOnEngineRunning: true,
    relatedKeys: ['fuel_flow', 'speed', 'trip_avg_economy'],
  ),
  MetricInfo(
    key: 'stft_b1',
    category: MetricCategory.fuel,
    title: 'Short-term fuel trim, bank 1',
    shortTitle: 'Short trim B1',
    unit: '%',
    decimals: 1,
    whatItIs:
        'Fuel trim is how much the engine computer is adding or removing fuel '
        'to keep the air–fuel mixture right. Short-term trim is its '
        'moment-to-moment correction: positive means adding fuel, negative '
        'means taking it away.',
    typical:
        'Flickers within about ±10% on a warm engine, and sits at 0% when the '
        'engine is cold or working hard.',
    whenToWorry:
        'It swings around by design, so look at long-term trim as well. If '
        'both sit well above zero, an air leak is a common cause; well below '
        'zero, too much fuel.',
    typicalMin: -10,
    typicalMax: 10,
    cautionBelow: -10,
    cautionAbove: 10,
    appliesTo: 'Petrol engines',
    dependsOnEngineRunning: true,
    relatedKeys: ['ltft_b1', 'o2_b1s1_voltage', 'fuel_system_status'],
  ),
  MetricInfo(
    key: 'ltft_b1',
    category: MetricCategory.fuel,
    title: 'Long-term fuel trim, bank 1',
    shortTitle: 'Long trim B1',
    unit: '%',
    decimals: 1,
    whatItIs:
        'The engine computer’s learned fuel correction for bank 1, built up '
        'over many drives. Positive means '
        'adding fuel, negative means taking it away.',
    typical:
        'Typically within ±5% on a healthy engine; up to ±10% is generally '
        'fine. It changes slowly and is remembered when you switch off.',
    whenToWorry:
        'Beyond about ±10% is worth investigating; past ±25% the computer is '
        'near its limit and usually sets a fault code. Positive trims often '
        'point to an air leak or weak fuel supply, negative ones to too much '
        'fuel.',
    typicalMin: -10,
    typicalMax: 10,
    cautionBelow: -10,
    cautionAbove: 10,
    alertBelow: -25,
    alertAbove: 25,
    appliesTo: 'Petrol engines',
    relatedKeys: ['stft_b1', 'ltft_b2', 'maf', 'fuel_pressure'],
  ),
  MetricInfo(
    key: 'stft_b2',
    category: MetricCategory.fuel,
    title: 'Short-term fuel trim, bank 2',
    shortTitle: 'Short trim B2',
    unit: '%',
    decimals: 1,
    whatItIs:
        'The engine computer’s moment-to-moment fuel correction for bank 2 – '
        'the second row of cylinders on a V6 or V8. Positive means it’s '
        'adding fuel to keep the mixture right; negative means taking it '
        'away.',
    typical:
        'Flickers within about ±10% on a warm engine, and sits at 0% when the '
        'engine is cold or working hard.',
    whenToWorry:
        'It swings around by design, so look at long-term trim too. If one '
        'bank differs a lot from the other, the problem is likely on that '
        'side of the engine.',
    typicalMin: -10,
    typicalMax: 10,
    cautionBelow: -10,
    cautionAbove: 10,
    appliesTo: 'Petrol V6 and V8 engines',
    dependsOnEngineRunning: true,
    relatedKeys: ['ltft_b2', 'stft_b1'],
  ),
  MetricInfo(
    key: 'ltft_b2',
    category: MetricCategory.fuel,
    title: 'Long-term fuel trim, bank 2',
    shortTitle: 'Long trim B2',
    unit: '%',
    decimals: 1,
    whatItIs:
        'The engine computer’s learned fuel correction for bank 2 – the '
        'second row of cylinders on a V6 or V8. Positive means adding fuel, '
        'negative means taking it away.',
    typical:
        'Typically within ±5% on a healthy engine; up to ±10% is generally '
        'fine. It changes slowly and is remembered when you switch off.',
    whenToWorry:
        'Beyond about ±10% is worth investigating; past ±25% the computer is '
        'near its limit and usually sets a fault code. If only one bank is '
        'off, look for a problem on that side, such as an air leak.',
    typicalMin: -10,
    typicalMax: 10,
    cautionBelow: -10,
    cautionAbove: 10,
    alertBelow: -25,
    alertAbove: 25,
    appliesTo: 'Petrol V6 and V8 engines',
    relatedKeys: ['stft_b2', 'ltft_b1'],
  ),
  MetricInfo(
    key: 'fuel_pressure',
    category: MetricCategory.fuel,
    title: 'Fuel pressure (gauge)',
    shortTitle: 'Fuel pressure',
    unit: 'kPa',
    decimals: 0,
    whatItIs:
        'The pressure of the fuel being fed to the injectors, measured above '
        'outside air pressure. Only some petrol engines report it.',
    typical:
        'Often about 250–450 kPa on engines that inject fuel into the intake, '
        'holding steady as you drive. Your workshop manual gives the exact '
        'figure.',
    whenToWorry:
        'Pressure that sags when you accelerate, or sits well below normal, '
        'can cause hesitation and lean running – often a tired fuel pump or a '
        'blocked filter. Have it checked if the car stumbles or is hard to '
        'start.',
    typicalMin: 250,
    typicalMax: 450,
    appliesTo: 'Petrol engines',
    dependsOnEngineRunning: true,
    relatedKeys: ['fuel_rail_pressure_rel', 'ltft_b1'],
  ),
  MetricInfo(
    key: 'fuel_rail_pressure_rel',
    category: MetricCategory.fuel,
    title: 'Fuel rail pressure (relative to manifold vacuum)',
    shortTitle: 'Rail pressure',
    unit: 'kPa',
    decimals: 0,
    whatItIs:
        'The fuel pressure in the rail that feeds the injectors, measured '
        'against the vacuum in the intake manifold. Some petrol engines '
        'report this instead of plain fuel pressure.',
    typical:
        'Usually steady at a few hundred kPa – roughly 250–400 kPa on many '
        'engines – because the system keeps the pressure across the '
        'injectors constant.',
    whenToWorry:
        'A reading that sags under load or sits well below normal can mean a '
        'weak fuel pump, a blocked filter or a faulty regulator. Have it '
        'checked if the engine hesitates.',
    typicalMin: 250,
    typicalMax: 400,
    appliesTo: 'Petrol engines',
    dependsOnEngineRunning: true,
    relatedKeys: ['fuel_pressure', 'ltft_b1'],
  ),
  MetricInfo(
    key: 'fuel_rail_gauge_pressure',
    category: MetricCategory.fuel,
    title: 'Fuel rail gauge pressure (diesel / direct injection)',
    shortTitle: 'Rail pressure',
    unit: 'MPa',
    decimals: 1,
    whatItIs:
        'The very high fuel pressure in the common rail that feeds the '
        'injectors on diesel and direct-injection petrol engines. Higher '
        'pressure sprays the fuel as a finer mist, so it burns more cleanly.',
    typical:
        'Changes a lot with load: often 25–40 MPa at idle on a common-rail '
        'diesel, rising past 100 MPa under load. Direct-injection petrol '
        'engines run lower, typically 3–20 MPa.',
    whenToWorry:
        'Low rail pressure is a common cause of hard starting, lack of power '
        'or a reduced-power mode. Note this reading and any fault codes for '
        'your mechanic.',
    appliesTo: 'Diesel and direct-injection engines',
    dependsOnEngineRunning: true,
    relatedKeys: ['fuel_rail_abs_pressure', 'injection_timing', 'fuel_rate'],
  ),
  MetricInfo(
    key: 'fuel_rail_abs_pressure',
    category: MetricCategory.fuel,
    title: 'Fuel rail absolute pressure',
    shortTitle: 'Rail pressure (abs)',
    unit: 'MPa',
    decimals: 1,
    whatItIs:
        'The fuel pressure in the rail that feeds the injectors, measured '
        'against a perfect vacuum rather than outside air – so it reads about '
        '0.1 MPa higher than a gauge reading would.',
    typical:
        'Depends on the engine: often 3–20 MPa on direct-injection petrol '
        'engines and 25 MPa to well over 100 MPa on common-rail diesels, '
        'rising with load.',
    whenToWorry:
        'Low or unsteady pressure can cause hard starting, hesitation or a '
        'reduced-power mode. Note the reading and any fault codes for your '
        'mechanic.',
    dependsOnEngineRunning: true,
    relatedKeys: ['fuel_rail_gauge_pressure', 'fuel_rate'],
  ),
  MetricInfo(
    key: 'commanded_lambda',
    category: MetricCategory.fuel,
    title: 'Commanded air–fuel equivalence ratio',
    shortTitle: 'Lambda',
    unit: 'λ',
    decimals: 2,
    whatItIs:
        'The air–fuel mixture the engine computer is aiming for, as lambda '
        '(λ). 1.00 is the ideal mix for clean running; below 1 is rich (extra '
        'fuel), above 1 is lean (extra air).',
    typical:
        'Close to 1.00 on a warm petrol engine; lower under hard '
        'acceleration or when cold. Diesels run lean, well above 1.',
    whenToWorry:
        'It’s a target, not a fault check. If it stays well below 1 when warm '
        'and cruising, the computer is running rich on purpose – often to '
        'protect the engine – so check for fault codes.',
    dependsOnEngineRunning: true,
    relatedKeys: ['o2_b1s1_voltage', 'stft_b1', 'fuel_flow'],
  ),
  MetricInfo(
    key: 'fuel_system_status',
    category: MetricCategory.fuel,
    title: 'Fuel system status',
    shortTitle: 'Fuel system',
    unit: '',
    decimals: 0,
    whatItIs:
        'Whether the engine computer is fine-tuning the fuel mixture using '
        'the oxygen sensor (closed loop) or running on preset values (open '
        'loop), and why.',
    typical:
        'Open loop for a short while after a cold start, under hard '
        'acceleration and when coasting; closed loop the rest of the time '
        'once warm.',
    whenToWorry:
        'If it reports a system fault or a feedback fault, the computer has '
        'found a problem with its mixture control – check for fault codes. If '
        'it never reaches closed loop once warm, have it checked.',
    appliesTo: 'Petrol engines',
    dependsOnEngineRunning: true,
    relatedKeys: ['stft_b1', 'o2_b1s1_voltage', 'coolant_temp'],
  ),
  MetricInfo(
    key: 'ethanol_percent',
    category: MetricCategory.fuel,
    title: 'Ethanol fuel content',
    shortTitle: 'Ethanol',
    unit: '%',
    decimals: 0,
    whatItIs:
        'The share of ethanol in the fuel in your tank, as worked out by '
        'flexible-fuel cars that can run on blends such as E10 or E85.',
    typical:
        'About 10% with E10, roughly 70–85% with E85 and close to 0% with '
        'straight petrol. It updates gradually after you fill up.',
    whenToWorry:
        'Use only the blends your car is approved for – check the fuel flap '
        'or owner’s manual. A reading that doesn’t match what you filled up '
        'with suggests the sensor needs checking.',
    appliesTo: 'Flexible-fuel vehicles',
    relatedKeys: ['fuel_type', 'ltft_b1'],
  ),
  MetricInfo(
    key: 'injection_timing',
    category: MetricCategory.fuel,
    title: 'Fuel injection timing',
    shortTitle: 'Injection timing',
    unit: '°',
    decimals: 1,
    whatItIs:
        'When the injectors spray fuel, in degrees of engine rotation '
        'relative to the piston reaching the top of its stroke. Mostly '
        'reported by diesel engines.',
    typical:
        'Changes constantly with engine speed and load, and the right values '
        'depend entirely on the engine. It’s mostly useful for a mechanic '
        'comparing against the maker’s figures.',
    whenToWorry:
        'There’s no general limit to watch. If a diesel knocks harshly, '
        'smokes or lacks power, a mechanic may look at this alongside rail '
        'pressure.',
    appliesTo: 'Diesel engines',
    dependsOnEngineRunning: true,
    relatedKeys: ['fuel_rail_gauge_pressure', 'rpm'],
  ),

  // ---------------------------------------------------- air & throttle --
  MetricInfo(
    key: 'throttle',
    category: MetricCategory.air,
    title: 'Throttle position',
    shortTitle: 'Throttle',
    unit: '%',
    decimals: 0,
    whatItIs:
        'How far open the throttle is – the valve that controls how much air '
        'the engine draws in. On most modern cars the computer moves it when '
        'you press the accelerator.',
    typical:
        'Rarely reads 0% when closed – often 10–20%, because of how the '
        'sensor is scaled – and may not reach 100% with your foot flat down.',
    whenToWorry:
        'If it doesn’t follow the pedal smoothly, or the car suddenly loses '
        'power with a warning light, it may be in a reduced-power '
        'safety mode. Check for fault codes and have it inspected.',
    relatedKeys: [
      'relative_throttle',
      'commanded_throttle',
      'relative_pedal',
      'engine_load',
    ],
  ),
  MetricInfo(
    key: 'relative_throttle',
    category: MetricCategory.air,
    title: 'Relative throttle position',
    shortTitle: 'Relative throttle',
    unit: '%',
    decimals: 0,
    whatItIs:
        'Throttle opening measured from where the computer has learned the '
        'throttle sits when closed, so it reads close to 0% with your foot '
        'off. That allows for wear and carbon build-up over time.',
    typical:
        'Near 0% with your foot off the accelerator, rising as you press it.',
    whenToWorry:
        'No fixed limit. A rough or high idle caused by a dirty throttle body '
        'is a common, usually simple fix for a mechanic – mention it if your '
        'idle has changed.',
    relatedKeys: ['throttle', 'commanded_throttle'],
  ),
  MetricInfo(
    key: 'throttle_b',
    category: MetricCategory.air,
    title: 'Absolute throttle position B',
    shortTitle: 'Throttle B',
    unit: '%',
    decimals: 0,
    whatItIs:
        'A second throttle-position sensor. Electronic throttles have two so '
        'the computer can cross-check them for safety.',
    typical:
        'Moves with the main throttle reading but is often scaled '
        'differently, so the two numbers don’t need to match.',
    whenToWorry:
        'If the two sensors disagree, the computer will usually limit power '
        'and set a fault code. Don’t diagnose from this number alone – scan '
        'for fault codes and have the throttle checked.',
    relatedKeys: ['throttle', 'commanded_throttle'],
  ),
  MetricInfo(
    key: 'commanded_throttle',
    category: MetricCategory.air,
    title: 'Commanded throttle actuator',
    shortTitle: 'Throttle target',
    unit: '%',
    decimals: 0,
    whatItIs:
        'How far the engine computer is telling the electronic throttle to '
        'open. Comparing it with the actual throttle position shows whether '
        'the throttle is doing what it’s told.',
    typical:
        'Closely tracks the actual throttle position; small differences are '
        'normal.',
    whenToWorry:
        'A lasting gap between commanded and actual throttle can mean a '
        'sticking or dirty throttle body. You’d usually also see a fault code '
        'and reduced power – have it checked.',
    relatedKeys: ['throttle', 'relative_pedal', 'relative_throttle'],
  ),
  MetricInfo(
    key: 'pedal_d',
    category: MetricCategory.air,
    title: 'Accelerator pedal position D',
    shortTitle: 'Pedal D',
    unit: '%',
    decimals: 0,
    whatItIs:
        'One of the accelerator pedal’s position sensors. Electronic pedals '
        'have two or three, so the computer can cross-check them and never '
        'act on a faulty signal.',
    typical:
        'Low with your foot off – often 10–20% – rising as you press. The '
        'other pedal sensor usually reads differently; that’s by design.',
    whenToWorry:
        'If the pedal sensors disagree, the car will usually limit power for '
        'safety and set a fault code. Have it checked if the pedal feels '
        'unresponsive or the car won’t rev.',
    relatedKeys: ['pedal_e', 'relative_pedal', 'commanded_throttle'],
  ),
  MetricInfo(
    key: 'pedal_e',
    category: MetricCategory.air,
    title: 'Accelerator pedal position E',
    shortTitle: 'Pedal E',
    unit: '%',
    decimals: 0,
    whatItIs:
        'A second accelerator pedal position sensor. The computer compares it '
        'with sensor D so a faulty signal can’t open the throttle on its own.',
    typical:
        'Rises as you press the pedal, often reading lower than sensor D or '
        'offset from it – that’s by design.',
    whenToWorry:
        'If the pedal sensors disagree, the car will usually limit power for '
        'safety and set a fault code. Have it checked if the pedal feels '
        'unresponsive or the car won’t rev.',
    relatedKeys: ['pedal_d', 'relative_pedal'],
  ),
  MetricInfo(
    key: 'relative_pedal',
    category: MetricCategory.air,
    title: 'Relative accelerator pedal position',
    shortTitle: 'Pedal',
    unit: '%',
    decimals: 0,
    whatItIs:
        'How far you’re pressing the accelerator, adjusted so foot-off reads '
        'close to 0%. It’s the clearest view of what you’re asking the engine '
        'to do.',
    typical: 'Near 0% with your foot off and close to 100% with it flat down.',
    whenToWorry:
        'Nothing to worry about on its own. It’s useful alongside throttle '
        'and torque readings when a car feels slow to respond.',
    relatedKeys: ['pedal_d', 'commanded_throttle', 'demand_torque'],
  ),
  MetricInfo(
    key: 'maf',
    category: MetricCategory.air,
    title: 'Mass air flow rate',
    shortTitle: 'MAF',
    unit: 'g/s',
    decimals: 1,
    whatItIs:
        'How much air the engine is drawing in, in grams per second, measured '
        'by the mass airflow (MAF) sensor in the intake. The computer uses it '
        'to work out how much fuel to add.',
    typical:
        'Roughly 2–7 g/s at a warm idle for most petrol cars – more for bigger '
        'engines – rising steeply with revs and load.',
    whenToWorry:
        'A low reading for the engine size, together with high '
        'positive fuel trims, can mean a dirty sensor or an air leak. Have it '
        'tested before replacing parts.',
    dependsOnEngineRunning: true,
    relatedKeys: ['engine_load', 'fuel_flow', 'ltft_b1', 'intake_air_temp'],
  ),
  MetricInfo(
    key: 'intake_map',
    category: MetricCategory.air,
    title: 'Intake manifold absolute pressure',
    shortTitle: 'MAP',
    unit: 'kPa',
    decimals: 0,
    whatItIs:
        'The air pressure inside the intake manifold, measured against a '
        'perfect vacuum. At idle the engine draws a strong vacuum; turbo '
        'engines push it above outside air pressure under boost.',
    typical:
        'Often 25–40 kPa at a warm idle, and close to outside air pressure '
        '(about 100 kPa at sea level) at full throttle or with the engine '
        'off.',
    whenToWorry:
        'A high reading at a warm idle (above about 50 kPa without a turbo) '
        'can mean a vacuum leak or a misfire. Ask a mechanic to check it with '
        'the fuel trims.',
    dependsOnEngineRunning: true,
    relatedKeys: ['baro_pressure', 'boost_pressure', 'engine_load'],
  ),
  MetricInfo(
    key: 'baro_pressure',
    category: MetricCategory.air,
    title: 'Barometric pressure',
    shortTitle: 'Barometric',
    unit: 'kPa',
    decimals: 0,
    whatItIs:
        'The outside air pressure where you are. The engine computer uses it '
        'to adjust fuel and timing for altitude and weather.',
    typical:
        'About 101 kPa at sea level, falling by roughly 1 kPa for every 100 m '
        'you climb – about 90 kPa at 1,000 m.',
    whenToWorry:
        'Nothing to worry about on its own. A reading far from what your '
        'altitude suggests may point to a faulty sensor.',
    relatedKeys: ['intake_map', 'boost_pressure'],
  ),
  MetricInfo(
    key: 'boost_pressure',
    category: MetricCategory.air,
    title: 'Boost pressure',
    shortTitle: 'Boost',
    unit: 'kPa',
    decimals: 0,
    whatItIs:
        'How far the intake pressure is above outside air pressure. Positive '
        'numbers are boost from a turbo or supercharger; negative numbers are '
        'vacuum, which is normal much of the time.',
    typical:
        'Negative at idle and gentle cruising – around −60 to −75 kPa at '
        'idle. Turbo engines show positive boost when accelerating, often '
        '50–150 kPa.',
    whenToWorry:
        'On a turbo engine, boost well below your usual figure at full '
        'throttle can mean a leaking intake hose or a turbo problem. Compare '
        'with your own readings and have it checked if it changes.',
    calculated: true,
    howCalculated:
        'Intake manifold pressure minus barometric pressure, both reported by '
        'the engine. Shown only when the vehicle reports both, so nothing is '
        'assumed about outside air pressure.',
    dependsOnEngineRunning: true,
    relatedKeys: ['intake_map', 'baro_pressure', 'absolute_load'],
  ),

  // ------------------------------------------------------- electrical --
  MetricInfo(
    key: 'module_voltage',
    category: MetricCategory.electrical,
    title: 'Control module voltage',
    shortTitle: 'Voltage',
    unit: 'V',
    decimals: 1,
    whatItIs:
        'The supply voltage reaching the engine computer. It closely follows '
        'your battery and charging system, though wiring can make it read a '
        'little lower.',
    typical:
        'About 13.5–14.8 V with the engine running, and 12.4–12.8 V from a '
        'healthy battery with the engine off. Cars with smart charging can '
        'dip lower at times.',
    whenToWorry:
        'Engine off, under 12.4 V is low and under 11.9 V may not start the '
        'car. Running, under 13 V suggests it isn’t charging and over 15 V '
        'is too high – have the charging system checked.',
    typicalMin: BatteryThresholds.resting75,
    typicalMax: BatteryThresholds.chargingMax,
    cautionBelow: BatteryThresholds.resting75,
    alertBelow: BatteryThresholds.restingFlat,
    alertAbove: BatteryThresholds.overCharging,
    whenRunning: _chargingVoltage,
    whenEngineOff: _restingVoltage,
    dependsOnEngineRunning: true,
    judgedAsShown: true,
    relatedKeys: ['adapter_voltage', 'hybrid_battery_life'],
  ),
  MetricInfo(
    key: 'adapter_voltage',
    category: MetricCategory.electrical,
    title: 'Battery voltage at the port',
    shortTitle: 'Battery at port',
    unit: 'V',
    decimals: 1,
    whatItIs:
        'Your battery voltage, measured by the scanner itself at the car’s '
        'diagnostic port – so it works even on cars that don’t report a '
        'voltage of their own.',
    typical:
        'About 13.5–14.8 V with the engine running and 12.4–12.8 V with it '
        'off. Scanners can differ from a multimeter by a tenth or two.',
    whenToWorry:
        'Engine off, under 12.4 V is low and under 11.9 V may not start the '
        'car – jump-start it, then have the battery tested. Running, under '
        '13 V or over 15 V needs a charging-system check.',
    typicalMin: BatteryThresholds.resting75,
    typicalMax: BatteryThresholds.chargingMax,
    cautionBelow: BatteryThresholds.resting75,
    alertBelow: BatteryThresholds.restingFlat,
    alertAbove: BatteryThresholds.overCharging,
    whenRunning: _chargingVoltage,
    whenEngineOff: _restingVoltage,
    dependsOnEngineRunning: true,
    judgedAsShown: true,
    relatedKeys: ['module_voltage'],
  ),
  MetricInfo(
    key: 'hybrid_battery_life',
    category: MetricCategory.electrical,
    title: 'Hybrid battery pack remaining life',
    shortTitle: 'Hybrid battery',
    unit: '%',
    decimals: 0,
    whatItIs:
        'The standard calls this "remaining life", but many hybrids use it to '
        'report how charged the high-voltage hybrid battery is right now, '
        'rather than its long-term health.',
    typical:
        'Moves up and down as you drive – charging when you brake or coast '
        'and draining when the electric motor helps. Many hybrids keep it '
        'roughly between 40% and 80%.',
    whenToWorry:
        'If it swings very quickly between low and high, or the car shows a '
        'hybrid system warning, have it checked by a qualified '
        'technician. It’s high voltage – never open it yourself.',
    appliesTo: 'Hybrids',
    relatedKeys: ['module_voltage', 'fuel_type'],
  ),

  // -------------------------------------------------------- emissions --
  MetricInfo(
    key: 'o2_b1s1_voltage',
    category: MetricCategory.emissions,
    title: 'Oxygen sensor 1 voltage, bank 1',
    shortTitle: 'O2 sensor 1',
    unit: 'V',
    decimals: 2,
    whatItIs:
        'The signal from the oxygen sensor before the catalytic converter. It '
        'tells the computer whether the exhaust is rich (extra fuel) or lean '
        '(extra air), so it can fine-tune the mixture.',
    typical:
        'On a warm petrol engine it flicks quickly between about 0.1 V (lean) '
        'and 0.9 V (rich). Some newer cars use a wide-range sensor here that '
        'doesn’t switch like this.',
    whenToWorry:
        'A sensor stuck high, stuck low or switching slowly once warm is '
        'worth checking, as it can raise fuel use and emissions. Scan for '
        'fault codes before replacing anything.',
    typicalMin: 0.1,
    typicalMax: 0.9,
    appliesTo: 'Petrol engines',
    dependsOnEngineRunning: true,
    relatedKeys: ['o2_b1s2_voltage', 'stft_b1', 'commanded_lambda'],
  ),
  MetricInfo(
    key: 'o2_b1s2_voltage',
    category: MetricCategory.emissions,
    title: 'Oxygen sensor 2 voltage, bank 1',
    shortTitle: 'O2 sensor 2',
    unit: 'V',
    decimals: 2,
    whatItIs:
        'The signal from the oxygen sensor after the catalytic converter. The '
        'computer compares it with sensor 1 to check the converter is still '
        'cleaning up the exhaust.',
    typical:
        'Fairly steady once warm – often around 0.5–0.8 V – because a working '
        'converter smooths out the swings that sensor 1 sees.',
    whenToWorry:
        'If it flicks up and down as quickly as sensor 1, the converter may '
        'not be working well, often with a code such as P0420. Have it '
        'checked – misfires and oil burning can damage a converter.',
    typicalMin: 0.5,
    typicalMax: 0.8,
    appliesTo: 'Petrol engines',
    dependsOnEngineRunning: true,
    relatedKeys: ['o2_b1s1_voltage', 'catalyst_temp_b1s1'],
  ),
  MetricInfo(
    key: 'commanded_egr',
    category: MetricCategory.emissions,
    title: 'Commanded EGR',
    shortTitle: 'EGR commanded',
    unit: '%',
    decimals: 0,
    whatItIs:
        'How far the engine computer is asking the exhaust gas recirculation '
        '(EGR) valve to open. EGR feeds a little exhaust back into the intake '
        'to cool combustion and cut nitrogen oxide (NOx) emissions.',
    typical:
        'Often 0% at idle and full throttle, opening partway when cruising. '
        'Diesels use far more EGR than petrol engines.',
    whenToWorry:
        'On its own this is just an instruction. If the EGR error stays large '
        'or the engine runs roughly, the valve may be sticking – common on '
        'diesels with carbon build-up. Have it checked.',
    dependsOnEngineRunning: true,
    relatedKeys: ['egr_error'],
  ),
  MetricInfo(
    key: 'egr_error',
    category: MetricCategory.emissions,
    title: 'EGR error',
    shortTitle: 'EGR error',
    unit: '%',
    decimals: 0,
    whatItIs:
        'The difference between where the engine computer wants the EGR valve '
        'and where it actually is, as a percentage. Close to zero means the '
        'valve is doing what it’s told.',
    typical:
        'Close to 0% while the valve is in use, with brief swings as it '
        'moves. Some cars show odd values while EGR is switched off, so judge '
        'it while cruising.',
    whenToWorry:
        'An error that stays large while cruising suggests a sticking or '
        'blocked EGR valve, which can cause rough running and fault codes. '
        'Have it checked.',
    dependsOnEngineRunning: true,
    relatedKeys: ['commanded_egr'],
  ),
  MetricInfo(
    key: 'evap_purge',
    category: MetricCategory.emissions,
    title: 'Commanded evaporative purge',
    shortTitle: 'Evap purge',
    unit: '%',
    decimals: 0,
    whatItIs:
        'How far the computer is opening the purge valve, which draws petrol '
        'vapour from a charcoal canister into the engine to be burned instead '
        'of escaping from the fuel tank.',
    typical:
        'Often 0% at idle on a cold engine, then cycling between 0% and '
        'partly open once warm and driving.',
    whenToWorry:
        'Nothing to worry about on its own. A rough idle just after '
        'refuelling or a fuel smell can point to a sticking purge valve – have '
        'it checked. Make sure the fuel cap clicks shut.',
    appliesTo: 'Petrol engines',
    dependsOnEngineRunning: true,
    relatedKeys: ['evap_vapor_pressure'],
  ),
  MetricInfo(
    key: 'evap_vapor_pressure',
    category: MetricCategory.emissions,
    title: 'Evap system vapour pressure',
    shortTitle: 'Evap pressure',
    unit: 'Pa',
    decimals: 0,
    whatItIs:
        'The pressure of petrol vapour in the fuel tank and its vapour '
        'system, in pascals (1,000 Pa is 1 kPa). The car uses it to test the '
        'system for leaks.',
    typical:
        'Usually within a few hundred pascals of zero. It moves with fuel '
        'temperature and during the car’s own leak tests.',
    whenToWorry:
        'A leak usually shows up as a fault code rather than an obvious '
        'reading. If you get one, check the fuel cap is tight and its seal '
        'undamaged first – it’s the most common cause.',
    appliesTo: 'Petrol engines',
    relatedKeys: ['evap_purge'],
  ),

  // --------------------------------------------- since codes were cleared --
  MetricInfo(
    key: 'distance_since_clear',
    category: MetricCategory.sinceCleared,
    title: 'Distance since codes were cleared',
    shortTitle: 'Distance since clear',
    unit: 'km',
    decimals: 0,
    whatItIs:
        'How far the car has been driven since its fault codes were last '
        'cleared – by a workshop, a scan tool or a disconnected battery.',
    typical:
        'Usually thousands of kilometres on a car that hasn’t had codes '
        'cleared lately. It stops counting at 65,535 km.',
    whenToWorry:
        'A low figure on a used car you’re looking at means codes were '
        'cleared recently. That can be innocent – after a repair or battery '
        'change – but it’s fair to ask why, and to check the readiness '
        'monitors.',
    relatedKeys: [
      'warmups_since_clear',
      'time_since_clear',
      'distance_with_mil',
    ],
  ),
  MetricInfo(
    key: 'warmups_since_clear',
    category: MetricCategory.sinceCleared,
    title: 'Warm-ups since codes were cleared',
    shortTitle: 'Warm-ups',
    unit: '',
    decimals: 0,
    whatItIs:
        'How many times the engine has warmed up since fault codes were last '
        'cleared. A warm-up counts when the coolant rises by at least 22°C '
        'from start-up and reaches about 70°C.',
    typical:
        'Counts up to 255 and stays there. A car driven most days gets there '
        'within a few months.',
    whenToWorry:
        'A low count on a used car means codes were cleared recently. Some '
        'self-tests need several warm-ups to finish, so ask why they were '
        'cleared and check the readiness monitors.',
    relatedKeys: ['distance_since_clear', 'time_since_clear'],
  ),
  MetricInfo(
    key: 'time_since_clear',
    category: MetricCategory.sinceCleared,
    title: 'Time since codes were cleared',
    shortTitle: 'Time since clear',
    unit: 'min',
    decimals: 0,
    whatItIs:
        'How long the engine has run since fault codes were last cleared, in '
        'minutes. Only time with the engine running counts.',
    typical:
        'Builds up to thousands of minutes on a car that hasn’t had codes '
        'cleared lately. It stops counting at 65,535 minutes – about 45 days '
        'of running.',
    whenToWorry:
        'A short time on a car you’re buying means codes were cleared '
        'recently. That’s not proof of a problem, but ask why and check the '
        'readiness monitors.',
    relatedKeys: ['distance_since_clear', 'warmups_since_clear'],
  ),
  MetricInfo(
    key: 'distance_with_mil',
    category: MetricCategory.sinceCleared,
    title: 'Distance driven with the check-engine light on',
    shortTitle: 'Distance, light on',
    unit: 'km',
    decimals: 0,
    whatItIs:
        'How far the car has been driven with the check-engine light on. '
        'That’s the amber engine-shaped warning light, also called the '
        'malfunction indicator lamp (MIL).',
    typical:
        '0 km on a car with no current faults. It goes back to zero when '
        'codes are cleared.',
    whenToWorry:
        'Anything above zero means the light has been on recently, so scan '
        'for fault codes to see why. If the light is flashing, ease off and '
        'get it checked soon – a bad misfire can damage the catalytic '
        'converter.',
    cautionAbove: 0,
    relatedKeys: ['time_with_mil', 'distance_since_clear'],
  ),
  MetricInfo(
    key: 'time_with_mil',
    category: MetricCategory.sinceCleared,
    title: 'Time run with the check-engine light on',
    shortTitle: 'Time, light on',
    unit: 'min',
    decimals: 0,
    whatItIs:
        'How long the engine has run with the check-engine light on, in '
        'minutes.',
    typical:
        '0 minutes on a car with no current faults. It goes back to zero when '
        'codes are cleared.',
    whenToWorry:
        'Anything above zero means the light has been on recently, so scan '
        'for fault codes to see why. A lot of time with the light on suggests '
        'a problem has been left for a while.',
    cautionAbove: 0,
    relatedKeys: ['distance_with_mil', 'time_since_clear'],
  ),

  // ---------------------------------------------------------- vehicle --
  MetricInfo(
    key: 'fuel_type',
    category: MetricCategory.vehicle,
    title: 'Fuel type',
    shortTitle: 'Fuel type',
    unit: '',
    decimals: 0,
    whatItIs:
        'The fuel the engine computer says the car uses – petrol, diesel, LPG '
        'or a hybrid, for example.',
    typical:
        'Doesn’t change, and should match what you put in the tank. Bi-fuel '
        'cars report the fuel they’re running on at the moment.',
    whenToWorry:
        'Nothing to worry about. The app uses it to decide whether fuel use '
        'can be estimated from airflow, which only works for petrol engines.',
    relatedKeys: ['ethanol_percent', 'fuel_flow'],
  ),
  MetricInfo(
    key: 'obd_standard',
    category: MetricCategory.vehicle,
    title: 'OBD standard',
    shortTitle: 'OBD standard',
    unit: '',
    decimals: 0,
    whatItIs:
        'The on-board diagnostics rules the car was built to, such as OBD-II '
        '(United States), EOBD (Europe) or JOBD (Japan). Cars sold in '
        'Australia follow one or more of these.',
    typical:
        'Doesn’t change. Most petrol cars sold new in Australia since the '
        'mid-2000s report EOBD, OBD-II or a combination.',
    whenToWorry:
        'Nothing to worry about – it’s for reference. It can help explain why '
        'some readings aren’t available on your car.',
    relatedKeys: ['fuel_type'],
  ),
  MetricInfo(
    key: 'reference_torque',
    category: MetricCategory.vehicle,
    title: 'Engine reference torque',
    shortTitle: 'Reference torque',
    unit: 'Nm',
    decimals: 0,
    whatItIs:
        'The torque figure, in newton-metres, that the engine computer treats '
        'as 100% when it reports torque as a percentage. It’s set by the '
        'manufacturer and is often close to the engine’s peak torque.',
    typical: 'Fixed for your engine – it never changes as you drive.',
    whenToWorry:
        'Nothing to worry about – it’s for reference. The app uses it to turn '
        'the percentage torque readings into newton-metres.',
    relatedKeys: ['actual_torque', 'demand_torque', 'engine_torque'],
  ),

  // ------------------------------------------------------------- trip --
  MetricInfo(
    key: 'trip_distance',
    category: MetricCategory.trip,
    title: 'Trip distance',
    shortTitle: 'Distance',
    unit: 'km',
    decimals: 1,
    whatItIs:
        'How far you’ve driven since you connected, added up by the app from '
        'your speed readings.',
    typical:
        'Counts up as you drive. It can differ a little from your car’s own '
        'trip meter, which uses its own sensors and rounding.',
    whenToWorry:
        'Nothing to worry about. Distance isn’t counted while live readings '
        'are paused or the scanner isn’t answering, so it can read low after '
        'a gap – the app says when that’s happened.',
    calculated: true,
    howCalculated:
        'Speed × time between readings, added up as you drive (using the '
        'average of each pair of readings). Gaps longer than 10 seconds, and '
        'readings without a speed, are left out rather than guessed.',
    relatedKeys: ['speed', 'trip_avg_speed', 'trip_duration'],
  ),
  MetricInfo(
    key: 'trip_duration',
    category: MetricCategory.trip,
    title: 'Trip time',
    shortTitle: 'Trip time',
    unit: 's',
    decimals: 0,
    whatItIs:
        'How long this trip has run, from the first live reading after you '
        'connected to the latest one.',
    typical:
        'Includes time stopped at lights and in traffic, and starts again '
        'each time you connect.',
    whenToWorry:
        'Nothing to worry about – it’s for reference. Compare it with moving '
        'time to see how much of the trip was spent stopped.',
    calculated: true,
    howCalculated:
        'Time from the first live reading of this connection to the latest '
        'one.',
    relatedKeys: ['trip_moving_time', 'trip_idle_time', 'trip_distance'],
  ),
  MetricInfo(
    key: 'trip_moving_time',
    category: MetricCategory.trip,
    title: 'Moving time',
    shortTitle: 'Moving',
    unit: 's',
    decimals: 0,
    whatItIs:
        'How much of this trip you spent actually moving, at 1 km/h or more.',
    typical:
        'Less than the trip time whenever you stop at lights or in traffic. '
        'On an open-road drive the two are close.',
    whenToWorry:
        'Nothing to worry about – it’s for reference, and it’s what the '
        'average speed is based on.',
    calculated: true,
    howCalculated:
        'Time between readings when the average speed was 1 km/h or more. '
        'Gaps longer than 10 seconds aren’t counted.',
    relatedKeys: ['trip_duration', 'trip_avg_speed', 'trip_idle_time'],
  ),
  MetricInfo(
    key: 'trip_idle_time',
    category: MetricCategory.trip,
    title: 'Idle time',
    shortTitle: 'Idling',
    unit: 's',
    decimals: 0,
    whatItIs:
        'How long the engine ran while the car was standing still – at '
        'lights, in traffic or warming up.',
    typical:
        'Depends on traffic. Idling burns fuel without going anywhere – often '
        '0.5–1.5 L an hour, depending on the engine.',
    whenToWorry:
        'Nothing to worry about. Long idles, such as warming up for several '
        'minutes on a cold morning, waste fuel – most engines warm up best by '
        'driving gently.',
    calculated: true,
    howCalculated:
        'Time between readings when the engine was running (above 0 rpm) and '
        'the car was doing less than 1 km/h. Gaps longer than 10 seconds '
        'aren’t counted.',
    relatedKeys: ['trip_duration', 'trip_moving_time', 'trip_fuel_used'],
  ),
  MetricInfo(
    key: 'trip_avg_speed',
    category: MetricCategory.trip,
    title: 'Average speed (moving)',
    shortTitle: 'Avg speed',
    unit: 'km/h',
    decimals: 0,
    whatItIs:
        'Your average speed for this trip, counting only the time you were '
        'moving.',
    typical:
        'Usually 20–40 km/h around town and higher on open roads. Stops don’t '
        'drag it down, so it shows how quickly you travel when you’re under '
        'way.',
    whenToWorry: 'Nothing to worry about – it’s for reference.',
    calculated: true,
    howCalculated: 'Distance covered while moving ÷ moving time.',
    relatedKeys: ['trip_distance', 'trip_moving_time', 'trip_max_speed'],
  ),
  MetricInfo(
    key: 'trip_max_speed',
    category: MetricCategory.trip,
    title: 'Top speed this trip',
    shortTitle: 'Top speed',
    unit: 'km/h',
    decimals: 0,
    whatItIs:
        'The highest speed the car reported during this trip, from the same '
        'readings as the live speed.',
    typical: 'Usually close to the highest speed limit on your route.',
    whenToWorry:
        'Nothing to worry about. A very brief peak between two readings can '
        'be missed, so it may read a little low.',
    calculated: true,
    howCalculated: 'The highest speed reading taken during this connection.',
    relatedKeys: ['speed', 'trip_avg_speed'],
  ),
  MetricInfo(
    key: 'trip_max_rpm',
    category: MetricCategory.trip,
    title: 'Highest engine speed this trip',
    shortTitle: 'Max RPM',
    unit: 'rpm',
    decimals: 0,
    whatItIs:
        'The highest engine speed, in revolutions per minute, reported during '
        'this trip.',
    typical:
        'Often 2,500–4,000 rpm in everyday driving, and higher after hard '
        'acceleration or a downhill gear change.',
    whenToWorry:
        'Nothing to worry about on its own. Regularly revving close to the '
        'red zone on your tachometer adds wear, especially before the engine '
        'is warm.',
    calculated: true,
    howCalculated:
        'The highest engine-speed reading taken during this connection. Brief '
        'peaks between readings can be missed.',
    relatedKeys: ['rpm', 'trip_max_speed'],
  ),
  MetricInfo(
    key: 'trip_fuel_used',
    category: MetricCategory.trip,
    title: 'Fuel used this trip',
    shortTitle: 'Fuel used',
    unit: 'L',
    decimals: 2,
    whatItIs:
        'How much fuel the engine has used since you connected, added up by '
        'the app from the fuel-flow readings.',
    typical:
        'Depends on the car and the drive – often 0.5–1 L for a 10 km run '
        'around town in a small car.',
    whenToWorry:
        'Nothing to worry about. When the engine doesn’t report its fuel rate '
        'this is an estimate, and if fuel readings were missing for part of '
        'the trip the total only covers the rest – the app says so.',
    calculated: true,
    howCalculated:
        'Fuel flow × time between readings, added up as you drive. It uses '
        'the engine’s fuel-rate reading or, on petrol engines, the airflow '
        'estimate. Gaps longer than 10 seconds aren’t filled in.',
    relatedKeys: ['fuel_flow', 'trip_avg_economy', 'fuel_level'],
  ),
  MetricInfo(
    key: 'trip_avg_economy',
    category: MetricCategory.trip,
    title: 'Average fuel economy',
    shortTitle: 'Avg fuel',
    unit: 'L/100 km',
    decimals: 1,
    whatItIs:
        'Your average fuel use for this trip, in litres per 100 km. Lower is '
        'better.',
    typical:
        'Many small cars average 6–9 L/100 km and larger SUVs and 4WDs 10–14, '
        'with more in town than on the highway.',
    whenToWorry:
        'If it’s noticeably higher than usual for the same kind of driving, '
        'check your tyre pressures first, then consider a service. Short trips '
        'and a cold engine always use more.',
    calculated: true,
    howCalculated:
        'Fuel used ÷ distance × 100, counting only the parts of the trip '
        'where both were recorded. Shown once you’ve covered at least 1 km.',
    relatedKeys: ['trip_fuel_used', 'trip_distance', 'fuel_economy'],
  ),
];

/// Battery voltage while the alternator charges, on the battery test's lines
/// (the same `VoltageLevel` the health score uses): under 13 V isn't
/// charging right now, under 12.6 V – the battery's own voltage – isn't
/// charging at all, and over 15 V is too high.
const MetricLimits _chargingVoltage = MetricLimits(
  typicalMin: BatteryThresholds.chargingMin,
  typicalMax: BatteryThresholds.chargingMax,
  cautionBelow: BatteryThresholds.notCharging,
  alertBelow: BatteryThresholds.discharging,
  alertAbove: BatteryThresholds.overCharging,
);

/// A resting battery with the engine off, on the battery test's lines:
/// under 12.4 V (about 75 % charged) is on the low side, under 11.9 V is
/// flat. The typical band is drawn to 12.8 V, a healthy lead-acid battery
/// at rest.
const MetricLimits _restingVoltage = MetricLimits(
  typicalMin: BatteryThresholds.resting75,
  typicalMax: 12.8,
  cautionBelow: BatteryThresholds.resting75,
  alertBelow: BatteryThresholds.restingFlat,
  alertAbove: BatteryThresholds.overCharging,
);

// Readiness monitors: continuous ones first, then the engine-specific ones in
// the bit order of PID 01 bytes C and D (spark, then compression ignition,
// with the EGR/VVT monitor they share last).
const List<MonitorInfo> _monitors = [
  MonitorInfo(
    key: 'misfire',
    name: 'Misfire',
    whatItChecks:
        'Watches every cylinder for misfires – when the fuel in a cylinder '
        'doesn’t burn properly.',
    whyNotReady:
        'On most cars it runs continuously while you drive, so it’s usually '
        'ready within minutes.',
  ),
  MonitorInfo(
    key: 'fuel_system',
    name: 'Fuel system',
    whatItChecks:
        'Checks the engine can keep its air–fuel mixture right, with fuel '
        'trims inside their limits.',
    whyNotReady:
        'Runs continuously and is normally ready after a short drive once the '
        'engine is warm.',
  ),
  MonitorInfo(
    key: 'components',
    name: 'Comprehensive components',
    whatItChecks:
        'Checks the engine’s sensors and other parts for wiring faults and '
        'for readings that are out of range or don’t make sense.',
    whyNotReady: 'Runs continuously and is usually ready almost straight away.',
  ),
  MonitorInfo(
    key: 'catalyst',
    name: 'Catalytic converter',
    whatItChecks:
        'Checks the catalytic converter is still cleaning up the exhaust, by '
        'comparing the oxygen sensors before and after it.',
    whyNotReady:
        'Needs steady driving at a constant speed with the engine fully warm '
        '– often 10–20 minutes on a main road or highway, sometimes over '
        'several drives.',
    appliesTo: 'Petrol engines',
  ),
  MonitorInfo(
    key: 'heated_catalyst',
    name: 'Heated catalyst',
    whatItChecks:
        'Checks the electric heater that warms some catalytic converters '
        'quickly after a cold start. Few cars have one.',
    whyNotReady: 'Needs a cold start followed by a normal drive.',
    appliesTo: 'Petrol engines',
  ),
  MonitorInfo(
    key: 'evap_system',
    name: 'Evaporative system',
    whatItChecks:
        'Checks the fuel tank, cap and vapour lines for leaks, so petrol '
        'vapour doesn’t escape into the air.',
    whyNotReady:
        'Often the slowest to finish. Many cars only run it after sitting for '
        'several hours or overnight, with the tank between about a quarter '
        'and three-quarters full and a mild outside temperature – it can '
        'take a week of normal driving.',
    appliesTo: 'Petrol engines',
  ),
  MonitorInfo(
    key: 'secondary_air',
    name: 'Secondary air system',
    whatItChecks:
        'Checks the pump that blows extra air into the exhaust after a cold '
        'start to help the catalytic converter warm up. Only some cars have '
        'one.',
    whyNotReady:
        'Needs a cold start, usually after the car has sat for several hours.',
    appliesTo: 'Petrol engines',
  ),
  MonitorInfo(
    key: 'ac_refrigerant',
    name: 'Petrol particulate filter',
    whatItChecks:
        'Checks the filter that traps soot from direct-injection petrol '
        'engines. Some older cars used this test slot for air-conditioning '
        'refrigerant instead.',
    whyNotReady:
        'Needs normal driving, including some longer trips, for the filter '
        'to be assessed. Only some cars run it.',
    appliesTo: 'Petrol engines',
  ),
  MonitorInfo(
    key: 'o2_sensor',
    name: 'Oxygen sensors',
    whatItChecks:
        'Checks the oxygen sensors respond quickly and accurately, since the '
        'engine relies on them to get the mixture right.',
    whyNotReady:
        'Usually finishes after a warm drive with some steady cruising and a '
        'spell of coasting off the accelerator.',
    appliesTo: 'Petrol engines',
  ),
  MonitorInfo(
    key: 'o2_sensor_heater',
    name: 'Oxygen sensor heaters',
    whatItChecks:
        'Checks the heaters that bring the oxygen sensors up to working '
        'temperature quickly after a start.',
    whyNotReady:
        'Usually finishes within a few minutes of driving after a cold start.',
    appliesTo: 'Petrol engines',
  ),
  MonitorInfo(
    key: 'nmhc_catalyst',
    name: 'NMHC catalyst',
    whatItChecks:
        'Checks the catalyst that cleans unburnt fuel (non-methane '
        'hydrocarbons, or NMHC) out of a diesel’s exhaust.',
    whyNotReady:
        'Usually needs a longer drive at a steady speed with the engine fully '
        'warm, and can take several trips.',
    appliesTo: 'Diesel engines',
  ),
  MonitorInfo(
    key: 'nox_scr',
    name: 'NOx after-treatment',
    whatItChecks:
        'Checks the system that removes nitrogen oxides (NOx) from a diesel’s '
        'exhaust – usually a catalyst that uses AdBlue, or a NOx trap.',
    whyNotReady:
        'Needs a fully warm engine and exhaust, often on a longer highway '
        'drive.',
    appliesTo: 'Diesel engines',
  ),
  MonitorInfo(
    key: 'boost_pressure',
    name: 'Boost pressure',
    whatItChecks:
        'Checks the turbocharger delivers the boost pressure the engine '
        'computer asks for.',
    whyNotReady:
        'Usually finishes after a warm drive that includes some firmer '
        'acceleration.',
    appliesTo: 'Diesel engines',
  ),
  MonitorInfo(
    key: 'exhaust_gas_sensor',
    name: 'Exhaust gas sensors',
    whatItChecks:
        'Checks the oxygen and NOx sensors in a diesel’s exhaust, which the '
        'emissions systems rely on.',
    whyNotReady:
        'Usually finishes after a warm drive that includes some coasting off '
        'the accelerator.',
    appliesTo: 'Diesel engines',
  ),
  MonitorInfo(
    key: 'pm_filter',
    name: 'Diesel particulate filter',
    whatItChecks:
        'Checks the diesel particulate filter (DPF), which traps soot, and '
        'the sensor that measures how full it is.',
    whyNotReady:
        'Often needs a longer run at highway speed so the filter can burn off '
        'its soot. Lots of short trips can stop it finishing.',
    appliesTo: 'Diesel engines',
  ),
  MonitorInfo(
    key: 'egr_vvt',
    name: 'EGR and variable valve timing',
    whatItChecks:
        'Checks the exhaust gas recirculation (EGR) valve and, on some '
        'engines, the variable valve timing system – both help with '
        'emissions, economy and power.',
    whyNotReady:
        'Often needs a drive that includes cruising and slowing down off the '
        'accelerator, sometimes over several trips.',
  ),
];
