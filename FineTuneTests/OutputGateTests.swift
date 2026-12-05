// FineTuneTests/OutputGateTests.swift
//
// Pure-value tests for ProcessTapController.advanceOutputGate (with PR #388:
// open stays open across silence so short sounds separated by silence aren't faded in).
// Phase encoding: 0 = armed (muted), 1 = ramping (half-cosine fade-in), 2 = open.

import Testing
import Foundation
@testable import FineTune

// MARK: - Constants used across the suites

private let silenceThreshold: Float = 0.0001
private let belowThreshold: Float = 0.00005  // ½ of threshold → silent
private let aboveThreshold: Float = 0.01     // 100× threshold → non-silent
private let defaultRampSamples: Float = 1920 // 40 ms @ 48 kHz
private let cosineTolerance: Float = 1e-5

// MARK: - Armed phase

@Suite("OutputGate — armed phase (0)")
struct OutputGateArmedTests {

    @Test("Armed + silent input stays armed, returns 0, no state change")
    func armedAndSilentStaysArmed() {
        var phase: UInt8 = 0
        var progress: Float = 0

        let mult = ProcessTapController.advanceOutputGate(
            phase: &phase,
            progress: &progress,
            maxPeak: belowThreshold,
            frameCount: 512,
            rampSamples: defaultRampSamples
        )

        #expect(mult == 0)
        #expect(phase == 0)
        #expect(progress == 0)
    }

    @Test("Armed + non-silent input enters ramping; entry buffer outputs 0")
    func armedAndNonSilentEntersRamping() {
        var phase: UInt8 = 0
        var progress: Float = 0.5

        let mult = ProcessTapController.advanceOutputGate(
            phase: &phase,
            progress: &progress,
            maxPeak: aboveThreshold,
            frameCount: 512,
            rampSamples: defaultRampSamples
        )

        #expect(mult == 0)
        #expect(phase == 1, "armed→ramping transition")
        #expect(progress == 0, "progress reset on entry to ramping")
    }

    @Test("Boundary: peak exactly == threshold is treated as silent (uses <=)")
    func peakEqualToThresholdIsSilent() {
        var phase: UInt8 = 0
        var progress: Float = 0

        let mult = ProcessTapController.advanceOutputGate(
            phase: &phase,
            progress: &progress,
            maxPeak: silenceThreshold,
            frameCount: 512,
            rampSamples: defaultRampSamples
        )

        #expect(mult == 0)
        #expect(phase == 0, "peak == threshold must NOT trigger ramping")
    }
}

// MARK: - Ramping phase

@Suite("OutputGate — ramping phase (1)")
struct OutputGateRampingTests {

    @Test("Progress advances by frameCount/rampSamples per call, clamped to 1.0",
          arguments: [256, 512, 1024])
    func progressAdvancesLinearlyPerCall(frameCount: Int) {
        var phase: UInt8 = 1
        var progress: Float = 0

        let delta = Float(frameCount) / defaultRampSamples
        _ = ProcessTapController.advanceOutputGate(
            phase: &phase,
            progress: &progress,
            maxPeak: aboveThreshold,
            frameCount: frameCount,
            rampSamples: defaultRampSamples
        )
        #expect(abs(progress - delta) < 1e-6, "expected progress=\(delta), got \(progress)")
        #expect(phase == 1)

        _ = ProcessTapController.advanceOutputGate(
            phase: &phase,
            progress: &progress,
            maxPeak: aboveThreshold,
            frameCount: frameCount,
            rampSamples: defaultRampSamples
        )
        let expectedProgress = min(Float(1.0), 2 * delta)
        #expect(abs(progress - expectedProgress) < 1e-6, "expected progress=\(expectedProgress), got \(progress)")
        let expectedPhase: UInt8 = (2 * delta >= 1.0) ? 2 : 1
        #expect(phase == expectedPhase)
    }

    @Test("Ramping → open at progress >= 1.0; last ramping output ∈ [0,1), open output == 1.0")
    func rampingReachesOpenAtProgressOne() {
        var phase: UInt8 = 1
        var progress: Float = 0
        let frameCount = 256
        let stepsToOpen = Int((defaultRampSamples / Float(frameCount)).rounded(.up))

        var lastRampingOutput: Float = -1
        var openOutput: Float = -1
        var promotionStep: Int = -1

        for step in 1...(stepsToOpen + 1) {
            let mult = ProcessTapController.advanceOutputGate(
                phase: &phase,
                progress: &progress,
                maxPeak: aboveThreshold,
                frameCount: frameCount,
                rampSamples: defaultRampSamples
            )
            if phase == 2 && promotionStep < 0 {
                promotionStep = step
                openOutput = mult
            } else if phase == 1 {
                lastRampingOutput = mult
            }
        }

        #expect(promotionStep > 0)
        #expect(lastRampingOutput >= 0 && lastRampingOutput < 1.0)
        #expect(openOutput == 1.0)
        #expect(phase == 2)
    }

    @Test("Half-cosine ramp output values at progress 0/0.25/0.5/0.75/1.0",
          arguments: [
            (Float(0.0),  Float(0.0)),
            (Float(0.25), Float(0.5) * (1 - cos(Float.pi * 0.25))),
            (Float(0.5),  Float(0.5)),
            (Float(0.75), Float(0.5) * (1 - cos(Float.pi * 0.75))),
            (Float(1.0),  Float(1.0)),
          ])
    func halfCosineRampValues(target: Float, expected: Float) {
        var phase: UInt8 = 1
        var progress: Float = target

        let mult = ProcessTapController.advanceOutputGate(
            phase: &phase,
            progress: &progress,
            maxPeak: aboveThreshold,
            frameCount: 0,
            rampSamples: defaultRampSamples
        )

        #expect(abs(mult - expected) < cosineTolerance)

        if target >= 1.0 {
            #expect(phase == 2)
        } else {
            #expect(phase == 1)
        }
    }
}

// MARK: - Open phase (PR #388: stays open across silence)

@Suite("OutputGate — open phase (2)")
struct OutputGateOpenTests {

    @Test("Open stays open and returns 1.0 across non-silent and sustained silent buffers")
    func openStaysOpenAcrossSilence() {
        var phase: UInt8 = 2
        var progress: Float = 1.0

        for _ in 0..<20 {
            let mult = ProcessTapController.advanceOutputGate(
                phase: &phase,
                progress: &progress,
                maxPeak: belowThreshold,
                frameCount: 1024,
                rampSamples: defaultRampSamples
            )
            #expect(mult == 1.0)
            #expect(phase == 2)
        }

        let afterSound = ProcessTapController.advanceOutputGate(
            phase: &phase,
            progress: &progress,
            maxPeak: aboveThreshold,
            frameCount: 512,
            rampSamples: defaultRampSamples
        )
        #expect(afterSound == 1.0)
        #expect(phase == 2)
    }
}

// MARK: - Peak detection across all channels (regression #429)

@Suite("OutputGate — peak detection (#429)")
struct OutputGatePeakDetectionTests {

    @Test("maxSamplePeak detects signal panned to channel 1 only")
    func maxSamplePeakDetectsHardPannedSignal() {
        let samples: [Float] = [
            0.0, 0.5,
            0.0, 0.7,
            0.0, 0.6,
            0.0, -0.4,
        ]
        let peak = samples.withUnsafeBufferPointer { ptr in
            ProcessTapController.maxSamplePeak(samples: ptr.baseAddress!, count: samples.count)
        }
        #expect(abs(peak - 0.7) < cosineTolerance)
    }

    @Test("maxSamplePeak returns 0 for an all-zero buffer")
    func maxSamplePeakReturnsZeroForSilence() {
        let samples: [Float] = [0.0, 0.0, 0.0, 0.0]
        let peak = samples.withUnsafeBufferPointer { ptr in
            ProcessTapController.maxSamplePeak(samples: ptr.baseAddress!, count: samples.count)
        }
        #expect(peak == 0)
    }
}
