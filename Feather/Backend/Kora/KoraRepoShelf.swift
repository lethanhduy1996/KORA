//
//  KoraRepoShelf.swift
//  KORA
//
//  Kệ nguồn gợi ý: thêm nhanh các kho ứng dụng (AltStore / Feather / Provenance…)
//  chỉ bằng một nút, khỏi phải dán URL. Mỗi mục đều là JSON repo công khai.
//

import Foundation

struct KoraRepoShelfItem: Identifiable, Hashable {
    let id: String
    let name: String
    let detail: String
    let url: String
    let symbol: String
}

enum KoraRepoShelf {
    static let items: [KoraRepoShelfItem] = [
        .init(
            id: "altstore",
            name: "AltStore",
            detail: "Kho ứng dụng gốc của AltStore",
            url: "https://apps.altstore.io",
            symbol: "shippingbox.fill"
        ),
        .init(
            id: "sidestore-community",
            name: "SideStore Community",
            detail: "Kho cộng đồng lớn, nhiều app",
            url: "https://community-apps.sidestore.io/sidecommunity.json",
            symbol: "person.3.fill"
        ),
        .init(
            id: "provenance",
            name: "Provenance",
            detail: "Giả lập máy chơi game",
            url: "https://provenance-emu.com/apps.json",
            symbol: "gamecontroller.fill"
        ),
        .init(
            id: "utm",
            name: "UTM",
            detail: "Máy ảo cho iPhone / iPad",
            url: "https://alt.getutm.app",
            symbol: "desktopcomputer"
        ),
        .init(
            id: "aidoku",
            name: "Aidoku",
            detail: "Trình đọc truyện tranh",
            url: "https://raw.githubusercontent.com/Aidoku/Aidoku/altstore/apps.json",
            symbol: "book.fill"
        ),
        .init(
            id: "livecontainer",
            name: "LiveContainer",
            detail: "Chạy app phụ trong một app",
            url: "https://raw.githubusercontent.com/LiveContainer/LiveContainer/refs/heads/main/apps.json",
            symbol: "square.stack.3d.up.fill"
        ),
        .init(
            id: "ppsspp",
            name: "PPSSPP",
            detail: "Giả lập PSP",
            url: "https://www.ppsspp.org/files/3_0_3/altstore.json",
            symbol: "memorychip.fill"
        ),
        .init(
            id: "itorrent",
            name: "iTorrent",
            detail: "Tải torrent trên iOS",
            url: "https://xitrix.github.io/iTorrent/AltStore.json",
            symbol: "arrow.down.circle.fill"
        )
    ]
}
