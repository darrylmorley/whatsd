#!/usr/bin/env swift
// Renders the app's SF Symbol glyph, white on transparent, for the Icon
// Composer document.
//
// It has to be a PNG, not an SVG. Icon Composer treats an SVG layer as a shape
// mask: strokes are dropped and the colour is ignored, so the system tints the
// mask per appearance and the glyph comes out plate-blue in dark mode. A PNG
// layer keeps its own pixels, so the glyph stays white in every appearance.

import Cocoa

guard CommandLine.arguments.count >= 2 else {
    FileHandle.standardError.write(Data("usage: generate-glyph.swift <output.png>\n".utf8))
    exit(1)
}

let outPath = CommandLine.arguments[1]
let size: CGFloat = 1024

// Fraction of the canvas the glyph's longest edge should occupy. macOS draws
// the plate itself, so this is measured against the full canvas.
let glyphFraction: CGFloat = 0.50

let config = NSImage.SymbolConfiguration(pointSize: size * glyphFraction, weight: .regular)
    .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))

guard let symbol = NSImage(systemSymbolName: "sdcard", accessibilityDescription: nil)?
    .withSymbolConfiguration(config) else {
    FileHandle.standardError.write(Data("symbol \("sdcard") not found\n".utf8))
    exit(1)
}

let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
    let s = symbol.size
    let scale = min(size * glyphFraction / s.width, size * glyphFraction / s.height)
    let w = s.width * scale, h = s.height * scale
    symbol.draw(in: NSRect(x: (size - w) / 2, y: (size - h) / 2, width: w, height: h))
    return true
}

guard let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write(Data("encode failed\n".utf8))
    exit(1)
}

try png.write(to: URL(fileURLWithPath: outPath))
