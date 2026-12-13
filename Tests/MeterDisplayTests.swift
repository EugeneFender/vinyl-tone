import Foundation

@main
struct MeterDisplayTests {
    @MainActor
    static func main() {
        let display = MeterDisplay()
        let quiet = VinylLevel(rms: 0.0014, peak: 0.002)
        let loud = VinylLevel(rms: 0.7, peak: 0.95)
        let over = VinylLevel(rms: 0.8, peak: 1.1)
        let zero = VinylLevel()
        display.update(VinylMeters(inputLeft: quiet, inputRight: loud,
                                   outputLeft: over, outputRight: zero), now: 1)
        let initial = display.readings
        precondition(abs(initial[0].peak + 53.9794) < 0.001)
        precondition((initial[1].peak * 10).rounded() == -4)
        precondition(initial[2].overloaded && !initial[1].overloaded)
        precondition(initial[3].peak == -.infinity)
        display.update(VinylMeters(), now: 2.49)
        precondition(display.readings[2].overloaded)
        precondition(display.readings[1].held == initial[1].peak)
        precondition(display.readings[1].peak < initial[1].peak)
        display.update(VinylMeters(), now: 2.5)
        precondition(!display.readings[2].overloaded)
        precondition(display.readings[1].held < initial[1].peak)
        display.update(VinylMeters(), now: 3.1)
        precondition(!display.hasInput)
        display.update(VinylMeters(inputLeft: loud, inputRight: quiet,
                                   outputLeft: zero, outputRight: over), now: 4)
        precondition(display.readings[1].peak == initial[0].peak)
        display.reset()
        precondition(display.readings.allSatisfy { $0 == MeterReading() })
        print("Meter display passed")
    }
}
