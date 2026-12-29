import Testing
import XCUIAutomation
import XCUITestKit

@MainActor
@Suite(.terminatesApp)
struct `PhoneIO Helper` {
  @Test
  func `lists sessions in its panel and opens Settings from there`() async {
    let panel = await PanelScreen.launch(sessions: ["Atlas:waiting", "Beacon:working"])
    await panel.assertLists(session: "Atlas")
    await panel.showOtherSessions()
    await panel.assertLists(session: "Beacon")

    _ = await panel.openSettings()
  }

  @Test
  func `reports unfinished setup in the menu bar and opens Setup from the panel`() async {
    let panel = await PanelScreen.launch(setup: ["agents"])
    await panel.assertMenuBarReports("Calls need an OpenAI API key")

    let setup = await panel.finishSettingUp()
    await setup.assertStep("openAIKey", isDone: false)
  }

  @Test
  func `shares a folder with calls and stops sharing it`() async {
    let settings = await PanelScreen.launch().openSettings().showProjects()

    await settings.addFolder(path: "/Users/Shared")
    await settings.assertShares(folder: "Shared", true)

    await settings.deleteFolder(named: "Shared")
    await settings.assertShares(folder: "Shared", false)
  }

  @Test
  func `keeps a ringing setting from one launch to the next`() async {
    let home = PanelScreen.newHome()
    let first = await PanelScreen.launch(home: home).openSettings().showRinging()
    await first.assertUnlockedWait("5 minutes")
    await first.chooseUnlockedWait("10 minutes").assertUnlockedWait("10 minutes")
    first.app.terminate()

    let second = await PanelScreen.launch(home: home).openSettings().showRinging()
    await second.assertUnlockedWait("10 minutes")
  }

  @Test
  func `checks off setup steps and takes the next one on Return`() async {
    let setup = await PanelScreen.launch(setup: ["agents"]).openSetup()
    await setup.assertStep("agents", isDone: true)
    await setup.assertStep("openAIKey", isDone: false)

    await setup.reviewAndCancelUninstall()
    await setup.pressReturn().saveOpenAIKey("test")
    await setup.assertStep("openAIKey", isDone: true)
    await setup.assertStep("phonePaired", isDone: false)
  }

  @Test
  func `switches from its own push key to the relay and offers the key again`() async {
    let settings = await PanelScreen.launch(hasOwnPushKey: true).openSettings().showCalls()
    await settings.assertRingsWithOwnKey("TESTKEY123")

    await settings.useRelay().openAndCancelPushKeySheet()
  }

  @Test
  func `shows its version, links and acknowledgements`() async {
    let about = await PanelScreen.launch().openAbout()
    await about.assertShowsIdentityAndLinks()
    await about.openAcknowledgements().closeAcknowledgements()
  }
}
