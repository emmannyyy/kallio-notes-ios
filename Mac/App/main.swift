import AppKit

let app = NSApplication.shared
_ = NotebookDocumentController()          // must be created before NSDocumentController.shared is used
let delegate = AppDelegate()
app.delegate = delegate
app.mainMenu = MainMenu.make()
app.run()
