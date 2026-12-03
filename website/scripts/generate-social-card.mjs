import { readFile, writeFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

import { ImageResponse } from "next/og.js";
import React from "react";

const WIDTH = 1200;
const HEIGHT = 630;
const PAPER = "#faf9f6";
const INK = "#202520";
const GREEN = "#b8f34a";

const scriptDirectory = dirname(fileURLToPath(import.meta.url));
const websiteDirectory = join(scriptDirectory, "..");
const outputPath = join(websiteDirectory, "public", "aotia-social.png");

const require = createRequire(import.meta.url);
const nextDirectory = dirname(require.resolve("next/package.json"));

const [icon, font] = await Promise.all([
  readFile(join(websiteDirectory, "public", "app-icon.png")),
  readFile(join(nextDirectory, "dist", "compiled", "@vercel", "og", "Geist-Regular.ttf")),
]);

const iconSource = `data:image/png;base64,${icon.toString("base64")}`;
const element = React.createElement;

function Box({ children, style }) {
  return element("div", { style }, children);
}

const card = element(
  Box,
  {
    style: {
      width: "100%",
      height: "100%",
      display: "flex",
      position: "relative",
      overflow: "hidden",
      backgroundColor: PAPER,
      color: INK,
      fontFamily: "Geist",
    },
  },
  element(Box, {
    style: {
      position: "absolute",
      width: 340,
      height: 340,
      right: -130,
      top: -180,
      borderRadius: 999,
      border: `52px solid ${GREEN}`,
      opacity: 0.65,
    },
  }),
  element(
    Box,
    {
      style: {
        width: 785,
        height: "100%",
        display: "flex",
        flexDirection: "column",
        padding: "54px 36px 50px 64px",
      },
    },
    element(
      Box,
      { style: { display: "flex", alignItems: "center" } },
      element("img", {
        src: iconSource,
        width: 64,
        height: 64,
        style: { borderRadius: 16 },
      }),
      element(
        Box,
        {
          style: {
            display: "flex",
            marginLeft: 18,
            fontSize: 30,
            letterSpacing: "-0.8px",
          },
        },
        "Aotia",
      ),
    ),
    element(
      Box,
      {
        style: {
          display: "flex",
          flexDirection: "column",
          marginTop: 44,
          fontSize: 70,
          lineHeight: 0.96,
          letterSpacing: "-4px",
        },
      },
      element(Box, { style: { display: "flex" } }, "Offline translation"),
      element(
        Box,
        { style: { display: "flex", alignItems: "center", marginTop: 10 } },
        "for ",
        element(
          Box,
          {
            style: {
              display: "flex",
              marginLeft: 16,
              padding: "3px 16px 8px",
              borderRadius: 12,
              backgroundColor: GREEN,
            },
          },
          "Mac",
        ),
      ),
    ),
    element(
      Box,
      {
        style: {
          display: "flex",
          maxWidth: 650,
          marginTop: 32,
          fontSize: 27,
          lineHeight: 1.25,
          letterSpacing: "-0.7px",
          color: "#465046",
        },
      },
      "Select text in your apps. Translate or rephrase locally.",
    ),
    element(
      Box,
      {
        style: {
          display: "flex",
          alignItems: "center",
          marginTop: "auto",
          fontSize: 21,
          letterSpacing: "-0.35px",
        },
      },
      "30 days free",
      element(Box, {
        style: {
          width: 5,
          height: 5,
          margin: "0 15px",
          borderRadius: 99,
          backgroundColor: "#7b867b",
        },
      }),
      "No account",
      element(Box, {
        style: {
          width: 5,
          height: 5,
          margin: "0 15px",
          borderRadius: 99,
          backgroundColor: "#7b867b",
        },
      }),
      "One-time purchase",
    ),
  ),
  element(
    Box,
    {
      style: {
        width: 351,
        height: 470,
        display: "flex",
        flexDirection: "column",
        position: "relative",
        alignSelf: "center",
        marginLeft: 8,
        borderRadius: 34,
        backgroundColor: INK,
        boxShadow: "0 24px 55px rgba(32, 37, 32, 0.16)",
        transform: "rotate(2deg)",
      },
    },
    element(
      Box,
      {
        style: {
          display: "flex",
          alignItems: "center",
          padding: "27px 28px 24px",
          color: PAPER,
          fontSize: 18,
          letterSpacing: "1.8px",
        },
      },
      element(Box, {
        style: {
          width: 10,
          height: 10,
          marginRight: 12,
          borderRadius: 99,
          backgroundColor: GREEN,
        },
      }),
      "SELECT",
    ),
    element(
      Box,
      {
        style: {
          height: 185,
          display: "flex",
          flexDirection: "column",
          justifyContent: "center",
          margin: "0 20px",
          padding: "0 27px",
          borderRadius: 22,
          backgroundColor: PAPER,
          color: INK,
        },
      },
      element(Box, {
        style: { width: 112, height: 11, borderRadius: 8, backgroundColor: "#d9ddd5" },
      }),
      element(Box, {
        style: {
          width: 242,
          height: 34,
          marginTop: 17,
          borderRadius: 7,
          backgroundColor: GREEN,
        },
      }),
      element(Box, {
        style: {
          width: 180,
          height: 11,
          marginTop: 17,
          borderRadius: 8,
          backgroundColor: "#d9ddd5",
        },
      }),
    ),
    element(Box, {
      style: {
        width: 2,
        height: 30,
        alignSelf: "center",
        backgroundColor: GREEN,
      },
    }),
    element(
      Box,
      {
        style: {
          display: "flex",
          alignItems: "center",
          justifyContent: "space-between",
          margin: "0 20px",
          padding: "21px 24px",
          borderRadius: 22,
          backgroundColor: GREEN,
          color: INK,
        },
      },
      element(
        Box,
        { style: { display: "flex", flexDirection: "column" } },
        element(Box, { style: { display: "flex", fontSize: 14, letterSpacing: "1.6px" } }, "TRANSLATE"),
        element(Box, { style: { display: "flex", marginTop: 6, fontSize: 24 } }, "Translate locally"),
      ),
      element("img", {
        src: iconSource,
        width: 62,
        height: 62,
        style: { borderRadius: 15 },
      }),
    ),
  ),
);

const response = new ImageResponse(card, {
  width: WIDTH,
  height: HEIGHT,
  fonts: [{ name: "Geist", data: font, weight: 400 }],
});

await writeFile(outputPath, Buffer.from(await response.arrayBuffer()));
console.log(`Generated ${outputPath} (${WIDTH}x${HEIGHT})`);
