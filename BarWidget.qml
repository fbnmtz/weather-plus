import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Ui

// The merged weather-plus pill: the original simple weather popup, plus the
// full Weather Plus view (forecast and radar) opened from its Details button.
// Service.qml is the one data source behind the Weather Plus view, however
// many monitors (and so bar widgets and panels) there are.
BarWidget {
  id: root
  moduleName: "weather-plus"

  readonly property var service: bar && bar.shell && typeof bar.shell.serviceFor === "function"
    ? bar.shell.serviceFor(moduleName) : null

  readonly property string barDisplay: setting("barDisplay", "icon")

  readonly property string barIconText: {
    var p = simpleLoader.item
    if (!p) return ""
    if (barDisplay === "temperature") return ""
    return p.label || ""
  }
  readonly property string barLabelText: {
    var p = simpleLoader.item
    if (!p) return ""
    var temp = (p.reportTempNum || "") + (p.current ? " " + p.tempUnit : "")
    if (barDisplay === "icon") return ""
    return temp.trim()
  }

  // The Weather Plus panel is only built while it is needed (and for a few
  // seconds after closing, for its close animation and a quick reopen); all
  // its data lives in the service.
  property bool detailsWanted: false

  function injectSimplePanel() {
    var target = simpleLoader.item
    if (!target) return
    if ("bar" in target) target.bar = root.bar
    if ("settings" in target) target.settings = root.settings
    if ("anchorItem" in target) target.anchorItem = button
    if ("hostWidget" in target) target.hostWidget = root
  }

  function injectDetailsPanel() {
    var target = detailsLoader.item
    if (!target) return
    if ("bar" in target) target.bar = root.bar
    if ("settings" in target) target.settings = root.settings
    if ("anchorItem" in target) target.anchorItem = button
    if ("hostWidget" in target) target.hostWidget = root
    if ("service" in target) target.service = root.service
  }

  // Hover tooltip: exactly the string the right-click notification sends.
  // `omarchy-notification-send "$(omarchy-weather-status)"` on right press
  // uses the output of omarchy-weather-status as the notification headline;
  // keep a cached copy of that same output for the bar tooltip.
  property string notificationText: ""

  function refreshNotificationText() {
    if (weatherStatusProc.running) return
    weatherStatusProc.running = true
  }

  onNotificationTextChanged: {
    if (!notificationText) return
    if (bar && button.tooltipHovered) bar.showTooltip(button, notificationText)
  }

  // The settings on this widget's bar entry shape the forecast the service
  // builds (hour step, days); every monitor's entry is the same one.
  function pushSettings() {
    if (service) service.setDisplaySettings(settings)
  }

  function ensureDetails() {
    unloadDetails.stop()
    detailsWanted = true
  }

  readonly property bool simpleOpened: simpleLoader.item ? simpleLoader.item.opened === true : false
  readonly property bool detailsOpened: detailsLoader.item ? detailsLoader.item.opened === true : false
  readonly property bool opened: simpleOpened || detailsOpened
  onOpenedChanged: if (!opened) unloadDetails.restart()

  function openSimple() {
    if (simpleLoader.item && simpleLoader.item.openFromHotkey) simpleLoader.item.openFromHotkey()
  }

  function onWeatherCityChanged(city) {
    if (!service) return
    var loc = city ? { name: city.name, latitude: city.latitude, longitude: city.longitude } : null
    if (detailsOpened || detailsWanted) service.setLocationOverride(loc)
  }

  // The simple popup's footer hands over to the full Weather Plus view. Both
  // panels use this widget as their bar popout identity, so the simple popup
  // has to release the popout before the details popup asks for it.
  function openDetails() {
    if (service && simpleLoader.item) service.setLocationOverride(simpleLoader.item.selectedWorldCity
      ? { name: simpleLoader.item.selectedWorldCity.name, latitude: simpleLoader.item.selectedWorldCity.latitude, longitude: simpleLoader.item.selectedWorldCity.longitude }
      : null)
    if (simpleLoader.item && simpleLoader.item.close) simpleLoader.item.close()
    ensureDetails()
    // Deferred: the compact popup releases the bar popout while closing, so
    // the full view asks for it on the next tick. Also covers a loader that
    // has not been built yet when Details is clicked.
    Qt.callLater(function() {
      if (!detailsLoader.item) return
      if (detailsLoader.item.openFromHotkey) detailsLoader.item.openFromHotkey()
      else if (detailsLoader.item.open) detailsLoader.item.open()
    })
  }

  // Shape contract for shell.summon/hide/toggle routing (Bar.findPanelWidget
  // requires open/close/opened on the bar-widget root).
  function open() {
    var action = service ? String(service.pendingAction || "") : ""
    // Actions that belong to the full view.
    if (action === "radar" || action === "terminalWindow" || action === "terminal") {
      openDetails()
      return
    }
    openSimple()
    if (action === "edit") {
      service.takePendingAction()
      if (simpleLoader.item && simpleLoader.item.startEditingLocation)
        simpleLoader.item.startEditingLocation()
    }
  }

  function close() {
    if (simpleLoader.item && simpleLoader.item.close) simpleLoader.item.close()
    if (detailsLoader.item && detailsLoader.item.close) detailsLoader.item.close()
  }

  function togglePanel() {
    if (root.opened) root.close()
    else root.openSimple()
  }

  function refresh() {
    if (simpleLoader.item && simpleLoader.item.refresh) simpleLoader.item.refresh()
  }

  readonly property bool popoutSwitchClosing: detailsOpened
    ? (detailsLoader.item ? detailsLoader.item.popoutSwitchClosing === true : false)
    : (simpleLoader.item ? simpleLoader.item.popoutSwitchClosing === true : false)

  function closeForPopoutSwitch() {
    if (detailsOpened && detailsLoader.item && detailsLoader.item.closeForPopoutSwitch)
      detailsLoader.item.closeForPopoutSwitch()
    else if (simpleLoader.item && simpleLoader.item.closeForPopoutSwitch)
      simpleLoader.item.closeForPopoutSwitch()
  }

  // An IPC action that needs the full view (radar, terminal, terminal window)
  // while the simple popup is the one open: switch to the details view.
  Connections {
    target: root.service
    function onPanelCommand(name) {
      if (!root.opened || !root.simpleOpened) return
      if (name === "edit") {
        if (simpleLoader.item && simpleLoader.item.startEditingLocation)
          simpleLoader.item.startEditingLocation()
      } else if (name === "radar" || name === "terminal" || name === "terminalWindow") {
        root.openDetails()
        if (name === "terminalWindow" && detailsLoader.item && detailsLoader.item.openTerminalWindow)
          Qt.callLater(detailsLoader.item.openTerminalWindow)
      }
    }
  }

  visible: simpleLoader.item && (barIconText !== "" || barLabelText !== "")
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Component.onCompleted: refreshNotificationText()

  onBarChanged: {
    injectSimplePanel()
    injectDetailsPanel()
  }
  onSettingsChanged: {
    injectSimplePanel()
    injectDetailsPanel()
    pushSettings()
  }
  onServiceChanged: {
    injectDetailsPanel()
    pushSettings()
  }

  Timer {
    id: unloadDetails
    interval: 5000
    onTriggered: if (!root.detailsOpened) root.detailsWanted = false
  }

  // Same command whose output right-click sends to omarchy-notification-send.
  Process {
    id: weatherStatusProc
    command: ["omarchy-weather-status"]
    running: false
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.notificationText = text.trim()
    }
  }

  Timer {
    id: weatherStatusTimer
    interval: 60000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refreshNotificationText()
  }

  Loader {
    id: simpleLoader
    active: true
    source: Qt.resolvedUrl("simple/Panel.qml")
    visible: false
    onLoaded: {
      root.injectSimplePanel()
      Qt.callLater(root.injectSimplePanel)
    }
  }

  Loader {
    id: detailsLoader
    active: root.detailsWanted
    // Synchronous, so open() can use the panel as soon as it asks for it.
    asynchronous: false
    source: Qt.resolvedUrl("Panel.qml")
    visible: false
    onLoaded: {
      root.injectDetailsPanel()
      Qt.callLater(root.injectDetailsPanel)
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.barIconText
    labelText: root.barLabelText
    slotSize: Style.bar.statusSlot
    // Hover shows the same info right-click sends as a notification.
    tooltipText: root.notificationText

    onPressed: function(b) {
      if (!root.bar) return
      if (b === Qt.RightButton) root.bar.run("omarchy-notification-send \"$(omarchy-weather-status)\"")
      else if (b === Qt.MiddleButton) root.refresh()
      else root.togglePanel()
    }
  }
}
