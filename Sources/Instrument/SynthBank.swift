import Foundation

// A recipe is a self-contained snapshot. IDs select engines, never offsets into
// this list. Reordering a bank cannot change a saved sound or recorded note.
extension SynthEngine {
    var recipes: [SynthDesign] { Self.bank[self]! }

    // First recipes use the OP-XY Agent's new-project settings where available.
    // The four engine dials and the filter/clock depths below are percentages.
    private static let bank: [SynthEngine: [SynthDesign]] = {
        func voice(_ name: String, _ a: Double, _ b: Double, _ c: Double, _ d: Double,
                   _ filter: ToneFilter, _ cutoff: Double, _ resonance: Double, _ sweep: Double,
                   _ wave: ModWave = .sine, _ target: ModTarget = .cutoff,
                   _ depth: Double = 0, _ rate: ModRate = .half, _ clock: ModSync? = nil) -> SynthDesign {
            SynthDesign(name: name, macros: [a,b,c,d].map { $0/100 }, filter: filter,
                        cutoff: cutoff/100, resonance: resonance/100, sweep: sweep/100,
                        wave: wave, target: target, depth: depth/100, rate: rate, clock: clock)
        }
        return [
            .prism: [
                voice("Shoulder",16,0,6,22,.low,40,24,69),
                voice("Narrow Sun",87,33.333,41,56,.ladder,64,31,36,.triangle,.first,32,.bar),
                voice("Slow Reese",25,11.111,89,67,.ladder,48,35,63,.sine,.cutoff,22,.bar),
                voice("Cathedral",54,22.222,39,79,.low,67,11,42,.drift,.pan,20,.half),
                voice("Low Strings",9,11.111,51,96,.low,57,13,49,.sine,.first,25,.twoBars),
                voice("Plasma",67,55.556,21,40,.notch,56,57,77,.ramp,.cutoff,25,.dotted),
                voice("Low Light",21,11.111,24,29,.ladder,51,23,61,.duck,.level,59,.quarter,.grid)
            ],
            .electric: [
                voice("Beach Bum",0,0,54,41,.low,77,6,62),
                voice("Honeycomb",27,42,22,13,.low,68,12,54,.sine,.pan,44,.half),
                voice("Porcelain",5,7,39,94,.high,16,15,47,.triangle,.pan,25,.dotted),
                voice("Bark",81,73,85,32,.ladder,65,17,74),
                voice("Vibraphone",19,8,4,64,.low,80,18,50,.sine,.level,38,.triplet),
                voice("Fuse",67,90,60,85,.notch,52,41,28,.drift,.first,24,.half),
                voice("Bell Buoy",29,26,38,90,.low,81,10,63,.sine,.pan,56,.bar,.grid)
            ],
            .organ: [
                voice("Roundhouse",97,34,35,36,.low,61,9,52),
                voice("Estuary",4,13,72,61,.low,70,13,38,.sine,.pan,14,.bar),
                voice("Chapel",50,41,14,5,.low,78,11,50,.drift,.cutoff,13,.twoBars),
                voice("Squeeze",26,15,24,80,.high,19,24,47),
                voice("Spinning",74,18,92,85,.ladder,70,18,59,.sine,.fourth,27,.twoBars),
                voice("Low Choir",41,83,55,9,.low,51,21,42,.duck,.level,33,.quarter),
                voice("Wings",19,16,39,45,.low,51,23,47,.triangle,.cutoff,56,.dotted,.grid)
            ],
            .wave: [
                voice("Vowel",25,32,24,43,.low,75,13,44,.sine,.second,29,.bar),
                voice("Quicksilver",100,74,25,10,.low,74,9,79,.random,.second,44,.eighth),
                voice("Iris Bell",50,21,14,33,.low,78,19,56,.triangle,.pan,30,.dotted),
                voice("Hollow",37.5,26,22,37,.ladder,70,23,45,.drift,.third,31,.half),
                voice("Comb",75,38,34,19,.low,59,28,67,.ramp,.second,44,.quarter),
                voice("Lattice",12.5,48,12,17,.notch,66,50,36,.triangle,.cutoff,47,.bar),
                voice("Drawn",87.5,37,44,32,.low,72,12,46,.sine,.second,23,.half),
                voice("Overpass",62.5,54,12,18,.ladder,63,37,56,.duck,.cutoff,18,.quarter),
                voice("Nacre",0,29,39,58,.low,66,15,35,.sine,.second,40,.twoBars),
                voice("Sun Dog",25,46,13,22,.low,72,9,48,.sine,.second,71,.twoBars,.grid)
            ],
            .axis: [
                voice("Draemy",34.4,48.4,18.8,16.1,.low,71,14,42),
                voice("Open Fifth",23,62.5,31,9,.low,66,11,37,.triangle,.first,24,.bar),
                voice("Horsehair",66,32,84,23,.ladder,64,29,66,.drift,.third,19,.half),
                voice("Satin Bow",14,74,12,50,.low,69,8,40,.sine,.pan,23,.bar),
                voice("Fireflies",39,87.5,9,61,.notch,57,41,57,.sine,.first,37,.half),
                voice("Pizzicato",72,13,52,8,.ladder,45,25,93),
                voice("Cloud Ladder",24,51,25,11,.low,65,21,51,.triangle,.level,68,.half,.grid)
            ],
            .dissolve: [
                voice("Gaussian",0,9,32.6,0,.low,79,8,52),
                voice("Sea Smoke",47,12,54,26,.low,59,23,38,.drift,.first,33,.bar),
                voice("Felt Bass",6,75,50,6,.ladder,46,16,70),
                voice("Splinter",21,59,90,15,.notch,52,63,75,.triangle,.third,36,.dotted),
                voice("Murmur",74,38,23,45,.band,49,30,59,.drift,.cutoff,13,.half),
                voice("Compass",4,14,14,35,.low,77,11,50,.sine,.pan,65,.half),
                voice("Soft Rain",31,32,36,24,.low,72,20,54,.random,.third,49,.skip,.grid)
            ],
            .sync: [
                voice("Dielectric",14,9,100,19,.ladder,47,19,86),
                voice("Ferrite",39,41,8,5,.low,68,21,66,.sine,.first,26,.bar),
                voice("Rail Bass",6,82,11,1,.ladder,48,33,76,.duck,.level,25,.quarter),
                voice("Sparrow",65,37,27,24,.low,71,15,29,.drift,.first,21,.quarter),
                voice("Hot Wire",27,29,19,14,.ladder,72,35,47,.triangle,.first,46,.half),
                voice("Chopper",46,65,4,9,.low,52,40,64,.pulse,.cutoff,34,.eighth),
                voice("Kindling",27,22,41,6,.ladder,49,28,57,.pulse,.cutoff,43,.quarter,.grid)
            ],
            .simple: [
                voice("Marigold",57,29,16,83,.ladder,60,24,48,.sine,.second,19,.bar),
                voice("Big Square",100,0,18.3,0,.low,54,15,64),
                voice("Oboe",87,81,19,25,.low,69,13,45,.drift,.second,15,.half),
                voice("Mist Reed",66,61,74,66,.band,55,22,50,.drift,.cutoff,11,.bar),
                voice("Sunken",0,1,7,14,.ladder,43,47,81,.duck,.cutoff,16,.eighth),
                voice("Scatter",81,41,18,66,.low,61,39,54,.random,.second,58,.eighth),
                voice("Submarine",66,53,4,46,.ladder,42,29,62,.sine,.cutoff,38,.half,.grid)
            ],
            .band: [
                voice("Bandpasser",42,42,68,59,.low,71,8,43),
                voice("Fjord",19,75,38,91,.low,61,13,42,.drift,.first,29,.twoBars),
                voice("Membrane",66,85,12,36,.low,69,26,63,.sine,.first,33,.half),
                voice("Mistral",79,14,81,74,.high,39,12,32,.triangle,.pan,47,.bar),
                voice("Breathe",13,23,52,27,.low,57,15,46,.duck,.level,55,.dotted),
                voice("Rainstick",64,66,7,93,.notch,53,50,61,.random,.first,62,.triplet),
                voice("Mirage",22,77,45,63,.low,68,11,36,.drift,.pan,76,.dotted,.grid)
            ]
        ]
    }()
}

/// Full performances are separate from single-layer recipes. The preset
/// browser and the two hardware arrows use the same order.
enum SynthBank {
    struct Collection {
        let title: String
        let symbol: String
        let sounds: [Scene]
    }
    static let scenes = collections.flatMap(\.sounds)
    static let collections: [Collection] = {
        func v(_ engine: SynthEngine, _ index: Int, _ gain: Double, _ pan: Double = 0,
               _ octave: Int = 0, _ route: Routing = .both) -> Layer {
            var l = Layer(engine.rawValue, gain, octave, pan: pan, route: route)
            l.design = engine.recipes[index]
            return l
        }
        func set(_ name: String, _ a: Layer, _ b: Layer, _ c: Layer, _ mode: LayerBlend,
                 _ tone: Double, _ attack: Double, _ tail: Double, _ space: Double, _ echo: Double,
                 _ division: Double = 0.75) -> Scene {
            var s = Scene(name: name, layers: [a,b,c], tone: tone/100, attack: attack/100,
                          release: tail/100, vibrato: 0.075, reverb: space/100, delay: echo/100,
                          feedback: echo > 21 ? 0.38 : 0.23, compression: 0.31, drive: 0.035,
                          delayBeats: division)
            s.layerMode = mode
            return s
        }
        // Three matched pressure studies. The first voice owns the
        // attack. Leave space above the middle keys for the bow to enter.
        func dawn(_ name: String, _ a: Layer, _ b: Layer, _ c: Layer,
                  tail: Double = 0.63, space: Double = 0.54, echo: Double = 0.115) -> Scene {
            Scene(name: name, layers: [a, b, c], tone: 0.52, attack: 0.065, release: tail,
                  vibrato: 0.06, reverb: space, delay: echo, feedback: 0.24,
                  compression: 0.29, drive: 0.02, blend: .rise)
        }
        let tine = v(.electric, 1, 0.52, -0.14)
        return [
            Collection(title: "Electric keys", symbol: "pianokeys", sounds: [
                set("Beach Bum",v(.electric,0,0.79),v(.axis,0,0.32,-0.19),v(.wave,2,0.21,0.24,1,.melody),.rise,58,7,54,39,12),
                set("Sunday Rhodes",v(.electric,1,0.81),v(.organ,0,0.22,0.13),v(.band,1,0.19,-0.12,0,.chords),.stack,51,9,47,26,7),
                set("Cut Crystal",v(.electric,2,0.71),v(.wave,2,0.32,0.21),Layer(3,0.17,1,pan:-0.29),.stack,59,4,60,41,18),
                set("Worn Felt",Layer(17,0.68),v(.electric,3,0.45,-0.13),v(.simple,0,0.33,0.18,0,.melody),.rise,46,6,47,22,4),
                set("Rotor Keys",v(.organ,0,0.72),v(.electric,5,0.42,-0.09),v(.organ,1,0.22,0.30,1,.pad),.stack,55,6,28,21,11,0.5),
                dawn("Daybreak", Layer(17, 0.70, pan: 0.04), tine, v(.axis, 3, 0.58, 0.19)),
                set("Last Ferry",v(.electric,4,0.75),v(.band,0,0.27,0.25),v(.simple,2,0.26,-0.16,0,.chords),.stack,60,8,54,44,14)
            ]),
            Collection(title: "Bowed & breath", symbol: "wind", sounds: [
                set("Draemy",v(.axis,0,0.77),v(.band,0,0.29,-0.22),v(.wave,0,0.33,0.18,0,.melody),.rise,54,32,59,49,21),
                set("Catgut",v(.axis,2,0.68),Layer(13,0.68,pan:0.16,route:.melody),Layer(14,0.42,pan:-0.15,route:.chords),.morph,57,10,34,32,6),
                dawn("Sunbreak", Layer(18, 0.76, route: .melody), v(.electric, 1, 0.53, -0.14),
                     v(.axis, 3, 0.39, 0.19), tail: 0.57, space: 0.43),
                set("Reed Garden",v(.simple,2,0.64),v(.organ,3,0.43,0.13),Layer(15,0.46,pan:-0.09,route:.melody),.rise,50,15,34,28,11),
                set("Harmonium",v(.organ,3,0.62),v(.axis,1,0.57,-0.10,0,.melody),v(.band,4,0.25,0.15),.rise,50,22,46,29,13),
                set("Saturn Rings",v(.axis,3,0.66),v(.wave,6,0.55,0.17),v(.prism,4,0.34,-0.18,0,.chords),.morph,52,17,58,46,15),
                set("Air Column",v(.dissolve,1,0.68),Layer(15,0.61,pan:0.09,route:.melody),v(.simple,3,0.26,-0.17),.morph,60,16,47,37,17)
            ]),
            Collection(title: "Drifting pads", symbol: "cloud", sounds: [
                set("Bandpasser",v(.band,0,0.82),v(.axis,3,0.29,-0.22),v(.wave,5,0.19,0.23),.stack,54,30,68,49,17),
                set("Siren Choir",v(.wave,0,0.72),v(.organ,2,0.59,-0.18),v(.axis,0,0.33,0.18,0,.chords),.morph,57,27,68,52,19),
                dawn("Morning Glass", v(.electric, 1, 0.67, 0.06), Layer(10, 0.25, 1, pan: -0.18, route: .melody),
                     v(.axis, 3, 0.69, -0.12), echo: 0.20),
                set("Ice Shelf",v(.band,1,0.68),v(.wave,8,0.48,0.18),v(.axis,4,0.25,-0.23),.stack,59,36,71,42,20),
                set("Unlit Rooms",v(.wave,3,0.66),v(.dissolve,4,0.47,-0.18),v(.organ,5,0.39,0.27),.rise,49,23,52,35,16,1),
                set("Tall Ships",v(.prism,4,0.66),v(.band,3,0.42,-0.18),v(.prism,3,0.32,0.17,0,.melody),.rise,53,29,59,41,16),
                set("Salt Cathedral",v(.organ,2,0.74),v(.wave,6,0.27,0.25,1),v(.axis,1,0.32,-0.21,0,.melody),.stack,51,18,49,57,7)
            ]),
            Collection(title: "Bass", symbol: "speaker.wave.2", sounds: [
                set("Shoulder",v(.prism,0,0.79,0,-1),v(.simple,1,0.23,0.05,-1),v(.electric,3,0.33,-0.08,0,.pad),.rise,51,6,20,12,2),
                set("Black Voltage",v(.prism,2,0.72,0,-1),v(.sync,2,0.57,0,-1),v(.electric,0,0.35,0.12,0,.chords),.morph,54,5,27,13,6),
                set("Rubber Sole",v(.dissolve,2,0.76,0,-1),Layer(5,0.36),v(.simple,4,0.38,0.08),.rise,58,4,29,17,9,0.5),
                set("Pocket",v(.simple,1,0.58,0,-1),v(.electric,5,0.46,0.06),v(.organ,5,0.26,-0.10,0,.chords),.stack,47,5,19,9,3),
                set("Night Train",v(.sync,2,0.77,0,-1),v(.prism,1,0.36,0.11),v(.band,2,0.29,-0.21),.rise,53,6,25,16,7),
                set("Seismic",v(.simple,4,0.74,0,-1),v(.wave,4,0.47,0.10),v(.organ,0,0.32,-0.13,0,.chords),.rise,50,5,27,10,11,0.5)
            ]),
            Collection(title: "Solo voices", symbol: "waveform", sounds: [
                set("Gaussian",v(.dissolve,0,0.76),v(.wave,3,0.43,-0.17,0,.pad),v(.electric,1,0.49,0.19,0,.chords),.rise,66,10,48,41,18),
                set("Dielectric",v(.sync,0,0.77,0,-1),v(.electric,2,0.35,-0.19),v(.band,1,0.32,0.21),.rise,62,4,40,23,12,0.5),
                set("Wild Honey",v(.sync,1,0.64),v(.simple,0,0.42,-0.15),v(.organ,1,0.29,0.14,0,.chords),.stack,55,11,39,29,17),
                set("Flight Path",v(.sync,3,0.65),v(.axis,4,0.62,-0.12),v(.wave,8,0.47,0.12,0,.chords),.morph,57,12,41,31,19),
                set("Moth",v(.dissolve,5,0.69),v(.dissolve,3,0.61,0.12),v(.prism,4,0.37,-0.18,0,.chords),.morph,61,15,51,38,16),
                set("Arc Lamp",v(.prism,1,0.68),v(.sync,4,0.45,-0.11),v(.wave,5,0.28,0.19,0,.chords),.rise,59,11,39,24,16)
            ]),
            Collection(title: "Clockwork", symbol: "metronome", sounds: [
                set("Clock Coral",v(.wave,1,0.65),Layer(5,0.44,pan:-0.18),v(.band,5,0.26,0.24),.stack,63,5,37,28,26),
                set("Cut Paper",v(.axis,5,0.74),v(.simple,5,0.42,-0.16),v(.electric,2,0.33,0.22,1),.rise,61,5,32,26,24),
                set("Breakwater",v(.sync,5,0.66),v(.band,4,0.41,0.24),v(.wave,7,0.32,-0.16),.stack,55,9,27,27,19),
                set("Carbon Copy",v(.prism,5,0.67),v(.wave,4,0.53,0.13),v(.electric,0,0.30,-0.16,0,.chords),.morph,55,7,30,20,22),
                set("Signal Bloom",v(.band,2,0.71),v(.organ,4,0.51,-0.17),v(.wave,1,0.31,0.24),.rise,58,6,42,39,24),
                set("Soda Glass",v(.organ,4,0.60),v(.electric,4,0.41,0.18),v(.simple,5,0.30,-0.14),.stack,56,5,29,25,21,0.5)
            ]),
            // Each voice listens to a different division of the same clock.
            // A clean attack or unmodulated core keeps the softest touch clear.
            Collection(title: "Shared pulse", symbol: "waveform.path", sounds: [
                set("Moon Pool", v(.electric,6,0.71), v(.axis,6,0.35), v(.wave,9,0.19,0.09,1),
                    .rise,57,5,53,48,18),
                set("Wind Harp", v(.axis,6,0.70), v(.band,6,0.42), v(.electric,2,0.29,0.11,1),
                    .stack,56,14,51,53,19),
                set("Undercurrent", v(.simple,6,0.73,0,-1), v(.prism,6,0.44), v(.sync,6,0.29,-0.07,0,.melody),
                    .rise,52,4,24,15,9,0.5),
                set("Paper Lantern", v(.dissolve,6,0.69), v(.band,6,0.34,0,1), v(.organ,6,0.29,-0.13),
                    .stack,62,6,39,31,23),
                set("Shoreline", v(.wave,9,0.71), v(.organ,6,0.65), v(.band,6,0.40,0,0,.chords),
                    .morph,54,24,61,48,17,1),
                set("Night Ferry", v(.prism,6,0.62,0,-1), v(.sync,6,0.46), v(.electric,6,0.48),
                    .stack,55,5,30,22,16)
            ])
        ]
    }()
}
