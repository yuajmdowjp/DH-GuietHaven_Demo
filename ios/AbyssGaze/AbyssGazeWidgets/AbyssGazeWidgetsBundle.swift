import SwiftUI
import WidgetKit

@main
struct AbyssGazeWidgetsBundle: WidgetBundle {
    var body: some Widget {
        AbyssGazeStandByWidget()
        AbyssGazeTimerWidget()
        AbyssGazeMergedWideWidget()
        AbyssGazeSoloEyeWideWidget()
        AbyssGazeLiveActivity()
    }
}
