import AppKit

/// Baut die Menüleiste im Code auf (es gibt kein MainMenu.xib).
/// Systemeinträge wie „Diktat starten", „Emoji & Symbole", „Vollbildmodus" und die
/// Tab-Befehle ergänzt AppKit selbst – auf Deutsch, weil das Bündel `de` als Sprache führt.
enum MainMenu {
    static func build() -> NSMenu {
        let main = NSMenu(title: "Hauptmenü")
        main.addItem(submenuItem(appMenu()))
        main.addItem(submenuItem(fileMenu()))
        main.addItem(submenuItem(editMenu()))
        main.addItem(submenuItem(formatMenu()))
        main.addItem(submenuItem(viewMenu()))
        let window = windowMenu()
        main.addItem(submenuItem(window))
        let help = helpMenu()
        main.addItem(submenuItem(help))
        NSApp.windowsMenu = window
        NSApp.helpMenu = help
        return main
    }

    // MARK: - Menüs

    private static func appMenu() -> NSMenu {
        let name = appName
        let menu = NSMenu(title: name)
        menu.addItem(item("Über \(name)", #selector(NSApplication.orderFrontStandardAboutPanel(_:))))
        menu.addItem(.separator())
        menu.addItem(item("Einstellungen …", #selector(AppDelegate.showSettings(_:)), ","))
        menu.addItem(.separator())
        let services = NSMenu(title: "Dienste")
        NSApp.servicesMenu = services
        let servicesItem = NSMenuItem(title: "Dienste", action: nil, keyEquivalent: "")
        servicesItem.submenu = services
        menu.addItem(servicesItem)
        menu.addItem(.separator())
        menu.addItem(item("\(name) ausblenden", #selector(NSApplication.hide(_:)), "h"))
        menu.addItem(item("Andere ausblenden", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]))
        menu.addItem(item("Alle einblenden", #selector(NSApplication.unhideAllApplications(_:))))
        menu.addItem(.separator())
        menu.addItem(item("\(name) beenden", #selector(NSApplication.terminate(_:)), "q"))
        return menu
    }

    private static func fileMenu() -> NSMenu {
        let menu = NSMenu(title: "Ablage")
        menu.addItem(item("Neu", #selector(NSDocumentController.newDocument(_:)), "n"))
        menu.addItem(item("Neuer Tab", #selector(NSResponder.newWindowForTab(_:)), "t"))
        menu.addItem(item("Öffnen …", #selector(NSDocumentController.openDocument(_:)), "o"))

        let recent = NSMenu(title: "Benutzte Dokumente")
        // Kennzeichnet das Menü für AppKit, das es dann selbst mit den letzten Dokumenten füllt.
        recent.perform(NSSelectorFromString("_setMenuName:"), with: "NSRecentDocumentsMenu")
        recent.addItem(item("Einträge löschen", #selector(NSDocumentController.clearRecentDocuments(_:))))
        let recentItem = NSMenuItem(title: "Benutzte Dokumente", action: nil, keyEquivalent: "")
        recentItem.submenu = recent
        menu.addItem(recentItem)

        menu.addItem(item("Importieren …", #selector(MarkDocumentController.importDocument(_:)), "i", [.command, .shift]))
        menu.addItem(item("Als HTML exportieren …", #selector(MarkdownDocument.exportHTML(_:)), "e", [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item("Schließen", #selector(NSWindow.performClose(_:)), "w"))
        menu.addItem(item("Sichern …", #selector(NSDocument.save(_:)), "s"))
        menu.addItem(item("Duplizieren", #selector(NSDocument.duplicate(_:)), "s", [.command, .shift]))
        let saveAs = item("Sichern unter …", #selector(NSDocument.saveAs(_:)), "s", [.command, .shift, .option])
        saveAs.isAlternate = true
        menu.addItem(saveAs)
        menu.addItem(item("Umbenennen …", #selector(NSDocument.rename(_:))))
        menu.addItem(item("Bewegen …", #selector(NSDocument.move(_:))))
        menu.addItem(item("Zurücksetzen auf", #selector(NSDocument.revertToSaved(_:))))
        menu.addItem(.separator())
        menu.addItem(item("Papierformat …", #selector(NSDocument.runPageLayout(_:)), "p", [.command, .shift]))
        menu.addItem(item("Drucken …", #selector(NSDocument.printDocument(_:)), "p"))
        return menu
    }

    private static func editMenu() -> NSMenu {
        let menu = NSMenu(title: "Bearbeiten")
        menu.addItem(item("Widerrufen", Selector(("undo:")), "z"))
        menu.addItem(item("Wiederholen", Selector(("redo:")), "z", [.command, .shift]))
        menu.addItem(.separator())
        menu.addItem(item("Ausschneiden", #selector(NSText.cut(_:)), "x"))
        menu.addItem(item("Kopieren", #selector(NSText.copy(_:)), "c"))
        menu.addItem(item("Einsetzen", #selector(NSText.paste(_:)), "v"))
        menu.addItem(item("Einsetzen und Stil anpassen", #selector(NSTextView.pasteAsPlainText(_:)), "v", [.command, .shift, .option]))
        menu.addItem(item("Löschen", #selector(NSText.delete(_:))))
        menu.addItem(item("Alles auswählen", #selector(NSText.selectAll(_:)), "a"))
        menu.addItem(.separator())

        let find = NSMenu(title: "Suchen")
        find.addItem(finderItem("Suchen …", .showFindInterface, "f"))
        find.addItem(finderItem("Suchen und ersetzen …", .showReplaceInterface, "f", [.command, .option]))
        find.addItem(finderItem("Weitersuchen", .nextMatch, "g"))
        find.addItem(finderItem("Vorheriges suchen", .previousMatch, "g", [.command, .shift]))
        find.addItem(finderItem("Auswahl für Suche verwenden", .setSearchString, "e"))
        find.addItem(item("Zur Auswahl springen", #selector(NSResponder.centerSelectionInVisibleArea(_:)), "j"))
        menu.addItem(submenuItem(find))

        let spelling = NSMenu(title: "Rechtschreibung und Grammatik")
        spelling.addItem(item("Rechtschreibung und Grammatik einblenden", #selector(NSText.showGuessPanel(_:)), ":"))
        spelling.addItem(item("Dokument jetzt prüfen", #selector(NSText.checkSpelling(_:)), ";"))
        spelling.addItem(.separator())
        spelling.addItem(item("Rechtschreibung während der Texteingabe prüfen", #selector(NSTextView.toggleContinuousSpellChecking(_:))))
        spelling.addItem(item("Grammatik mit Rechtschreibung prüfen", #selector(NSTextView.toggleGrammarChecking(_:))))
        spelling.addItem(item("Rechtschreibung automatisch korrigieren", #selector(NSTextView.toggleAutomaticSpellingCorrection(_:))))
        menu.addItem(submenuItem(spelling))

        let substitutions = NSMenu(title: "Ersetzungen")
        substitutions.addItem(item("Ersetzungen einblenden", #selector(NSTextView.orderFrontSubstitutionsPanel(_:))))
        substitutions.addItem(.separator())
        substitutions.addItem(item("Intelligente Anführungszeichen", #selector(NSTextView.toggleAutomaticQuoteSubstitution(_:))))
        substitutions.addItem(item("Intelligente Striche", #selector(NSTextView.toggleAutomaticDashSubstitution(_:))))
        substitutions.addItem(item("Intelligente Links", #selector(NSTextView.toggleAutomaticLinkDetection(_:))))
        substitutions.addItem(item("Textersetzung", #selector(NSTextView.toggleAutomaticTextReplacement(_:))))
        menu.addItem(submenuItem(substitutions))

        let transformations = NSMenu(title: "Umwandlungen")
        transformations.addItem(item("In Großbuchstaben", #selector(NSResponder.uppercaseWord(_:))))
        transformations.addItem(item("In Kleinbuchstaben", #selector(NSResponder.lowercaseWord(_:))))
        transformations.addItem(item("Großschreibung am Wortanfang", #selector(NSResponder.capitalizeWord(_:))))
        menu.addItem(submenuItem(transformations))

        let speech = NSMenu(title: "Sprachausgabe")
        speech.addItem(item("Sprachausgabe starten", #selector(NSTextView.startSpeaking(_:))))
        speech.addItem(item("Sprachausgabe stoppen", #selector(NSTextView.stopSpeaking(_:))))
        menu.addItem(submenuItem(speech))
        return menu
    }

    private static func formatMenu() -> NSMenu {
        let menu = NSMenu(title: "Format")
        for action in [FormatAction.bold, .italic, .strikethrough, .inlineCode] {
            menu.addItem(action.menuItem())
        }
        menu.addItem(.separator())
        let headings = NSMenu(title: "Überschrift")
        for action in FormatAction.headings {
            headings.addItem(action.menuItem())
        }
        let headingItem = submenuItem(headings)
        headingItem.image = NSImage(systemSymbolName: "textformat.size", accessibilityDescription: nil)
        menu.addItem(headingItem)
        menu.addItem(.separator())
        for action in [FormatAction.link, .image] { menu.addItem(action.menuItem()) }
        menu.addItem(.separator())
        for action in [FormatAction.quote, .codeBlock] { menu.addItem(action.menuItem()) }
        menu.addItem(.separator())
        for action in [FormatAction.bulletList, .numberedList, .checklist] { menu.addItem(action.menuItem()) }
        menu.addItem(.separator())
        for action in [FormatAction.table, .horizontalRule] { menu.addItem(action.menuItem()) }
        return menu
    }

    private static func viewMenu() -> NSMenu {
        let menu = NSMenu(title: "Darstellung")
        for mode in ViewMode.allCases {
            let entry = item(mode.title, #selector(DocumentWindowController.setViewMode(_:)), "\(mode.rawValue + 1)")
            entry.tag = mode.rawValue
            menu.addItem(entry)
        }
        menu.addItem(.separator())
        menu.addItem(item("Vergrößern", #selector(DocumentWindowController.zoomInPane(_:)), "+"))
        // ⌘= für Tastaturen, auf denen „+" nur mit Umschalttaste erreichbar ist.
        let zoomInAlt = item("Vergrößern", #selector(DocumentWindowController.zoomInPane(_:)), "=")
        zoomInAlt.isHidden = true
        zoomInAlt.allowsKeyEquivalentWhenHidden = true
        menu.addItem(zoomInAlt)
        menu.addItem(item("Verkleinern", #selector(DocumentWindowController.zoomOutPane(_:)), "-"))
        menu.addItem(item("Originalgröße", #selector(DocumentWindowController.resetPaneZoom(_:)), "0"))
        menu.addItem(.separator())
        let tabs = NSMenu(title: "Tabs")
        for placement in TabPlacement.allCases {
            let entry = item(placement.title, #selector(AppDelegate.setTabPlacement(_:)))
            entry.tag = placement.rawValue
            tabs.addItem(entry)
        }
        menu.addItem(submenuItem(tabs))
        let appearance = NSMenu(title: "Erscheinungsbild")
        for setting in AppearanceSetting.allCases {
            let entry = item(setting.title, #selector(AppDelegate.setAppearanceSetting(_:)))
            entry.tag = setting.rawValue
            appearance.addItem(entry)
        }
        menu.addItem(submenuItem(appearance))
        menu.addItem(.separator())
        menu.addItem(item("Statusleiste ausblenden", #selector(AppDelegate.toggleStatusBar(_:)), "/"))
        menu.addItem(item("Symbolleiste einblenden", #selector(NSWindow.toggleToolbarShown(_:)), "t", [.command, .option]))
        menu.addItem(item("Symbolleiste anpassen …", #selector(NSWindow.runToolbarCustomizationPalette(_:))))
        return menu
    }

    private static func windowMenu() -> NSMenu {
        let menu = NSMenu(title: "Fenster")
        menu.addItem(item("Im Dock ablegen", #selector(NSWindow.performMiniaturize(_:)), "m"))
        menu.addItem(item("Zoomen", #selector(NSWindow.performZoom(_:))))
        menu.addItem(.separator())
        menu.addItem(item("Alle nach vorne bringen", #selector(NSApplication.arrangeInFront(_:))))
        return menu
    }

    private static func helpMenu() -> NSMenu {
        let menu = NSMenu(title: "Hilfe")
        menu.addItem(item("Markdown-Kurzreferenz", #selector(AppDelegate.showQuickReference(_:)), "?"))
        menu.addItem(.separator())
        menu.addItem(item("\(appName) auf GitHub", #selector(AppDelegate.openProjectPage(_:))))
        return menu
    }

    // MARK: - Helfer

    private static var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Mark"
    }

    private static func item(
        _ title: String,
        _ action: Selector?,
        _ key: String = "",
        _ modifiers: NSEvent.ModifierFlags = [.command]
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        if !key.isEmpty { item.keyEquivalentModifierMask = modifiers }
        return item
    }

    private static func finderItem(
        _ title: String,
        _ action: NSTextFinder.Action,
        _ key: String,
        _ modifiers: NSEvent.ModifierFlags = [.command]
    ) -> NSMenuItem {
        let item = self.item(title, #selector(NSResponder.performTextFinderAction(_:)), key, modifiers)
        item.tag = action.rawValue
        return item
    }

    private static func submenuItem(_ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
}
