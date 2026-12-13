import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { Type } from "typebox";
import { spawnSync } from "node:child_process";

function formatOsc52(text: string, inTmux: boolean): string {
  const encoded = Buffer.from(text, "utf8").toString("base64");
  if (inTmux) {
    return `\x1bPtmux;\x1b\x1b]52;c;${encoded}\x07\x1b\\`;
  }
  return `\x1b]52;c;${encoded}\x07`;
}

export default function (pi: ExtensionAPI) {
  pi.registerTool({
    name: "clip",
    label: "Clip",
    description:
      "Copy text to the user's clipboard (uses pbcopy on macOS, OSC 52 on other platforms). Only call after the user confirms.",
    promptSnippet: "Copy text to the user's clipboard",
    promptGuidelines: [
      "Use clip to copy commands or output to the user's clipboard only after the user confirms.",
    ],
    parameters: Type.Object({
      text: Type.String({ description: "Text to copy to the clipboard" }),
    }),
    async execute(_toolCallId, params) {
      if (process.platform === "darwin") {
        const result = spawnSync("/usr/bin/pbcopy", [], {
          input: params.text,
          encoding: "utf8",
        });
        if (result.error) {
          throw result.error;
        }
        if (result.status !== 0) {
          throw new Error(
            `pbcopy exited with status ${result.status}${result.stderr ? `: ${result.stderr.trim()}` : ""}`,
          );
        }
      } else {
        if (!process.stdout.isTTY) {
          throw new Error("Cannot write OSC 52 clipboard sequence: stdout is not a TTY.");
        }
        process.stdout.write(formatOsc52(params.text, Boolean(process.env.TMUX)));
      }

      const bytes = Buffer.byteLength(params.text, "utf8");
      return {
        content: [{ type: "text", text: `Copied ${bytes} bytes to clipboard.` }],
        details: { bytes },
      };
    },
  });
}
