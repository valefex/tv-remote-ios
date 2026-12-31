/// Remote control keys, independent of the TV brand.
/// Each driver translates them into its TV's command.
enum RemoteKey: Hashable, Sendable {
    case power, source, settings, tools, info, guide, home, back, exit
    case up, down, left, right, enter
    case volumeUp, volumeDown, mute
    case channelUp, channelDown, channelList, previousChannel
    case play, pause, stop, rewind, fastForward
    case red, green, yellow, blue
    case digit(Int)

    /// Samsung Tizen key code (KEY_…).
    var samsungCode: String? {
        switch self {
        case .power: return "KEY_POWER"
        case .source: return "KEY_SOURCE"
        case .settings: return "KEY_MENU"
        case .tools: return "KEY_TOOLS"
        case .info: return "KEY_INFO"
        case .guide: return "KEY_GUIDE"
        case .home: return "KEY_HOME"
        case .back: return "KEY_RETURN"
        case .exit: return "KEY_EXIT"
        case .up: return "KEY_UP"
        case .down: return "KEY_DOWN"
        case .left: return "KEY_LEFT"
        case .right: return "KEY_RIGHT"
        case .enter: return "KEY_ENTER"
        case .volumeUp: return "KEY_VOLUP"
        case .volumeDown: return "KEY_VOLDOWN"
        case .mute: return "KEY_MUTE"
        case .channelUp: return "KEY_CHUP"
        case .channelDown: return "KEY_CHDOWN"
        case .channelList: return "KEY_CH_LIST"
        case .previousChannel: return "KEY_PRECH"
        case .play: return "KEY_PLAY"
        case .pause: return "KEY_PAUSE"
        case .stop: return "KEY_STOP"
        case .rewind: return "KEY_REWIND"
        case .fastForward: return "KEY_FF"
        case .red: return "KEY_RED"
        case .green: return "KEY_GREEN"
        case .yellow: return "KEY_YELLOW"
        case .blue: return "KEY_CYAN"
        case .digit(let n): return "KEY_\(n)"
        }
    }

    /// LG webOS button name for the pointer input socket.
    var lgButton: String? {
        switch self {
        case .power: return "POWER"
        case .source: return "INPUT_HUB"
        case .settings: return "MENU"
        case .tools: return "QMENU"
        case .info: return "INFO"
        case .guide: return "GUIDE"
        case .home: return "HOME"
        case .back: return "BACK"
        case .exit: return "EXIT"
        case .up: return "UP"
        case .down: return "DOWN"
        case .left: return "LEFT"
        case .right: return "RIGHT"
        case .enter: return "ENTER"
        case .volumeUp: return "VOLUMEUP"
        case .volumeDown: return "VOLUMEDOWN"
        case .mute: return "MUTE"
        case .channelUp: return "CHANNELUP"
        case .channelDown: return "CHANNELDOWN"
        case .channelList: return "LIST"
        case .previousChannel: return nil
        case .play: return "PLAY"
        case .pause: return "PAUSE"
        case .stop: return "STOP"
        case .rewind: return "REWIND"
        case .fastForward: return "FASTFORWARD"
        case .red: return "RED"
        case .green: return "GREEN"
        case .yellow: return "YELLOW"
        case .blue: return "BLUE"
        case .digit(let n): return "\(n)"
        }
    }

    /// LG webOS: fallback request in case the pointer socket isn't open (yet).
    var lgFallbackURI: String? {
        switch self {
        case .volumeUp: return "ssap://audio/volumeUp"
        case .volumeDown: return "ssap://audio/volumeDown"
        case .channelUp: return "ssap://tv/channelUp"
        case .channelDown: return "ssap://tv/channelDown"
        default: return nil
        }
    }
}
