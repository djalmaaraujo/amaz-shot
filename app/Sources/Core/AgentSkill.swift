import Foundation

enum AgentSkill {
    static let name = "amazshot"

    static let markdown = """
    ---
    name: amazshot
    description: Take screenshots of the user's Mac screen, a window or an area, and open, annotate, pin or upload images with the Amazshot app. Use when you need to see what is on screen, show the user something visually, capture an app window to verify UI work, ask the user to mark up an image, or get a shareable link for an image.
    ---

    # Amazshot

    Amazshot is a macOS menu bar screenshot app. The `amazshot` command drives it.
    Captures run inside the app, so the terminal does not need Screen Recording
    access. The app starts in the background when needed.

    Every capture prints the absolute path of a PNG. Read that file to look at it.
    Errors go to stderr with exit code 1.

    ## See the screen

    ```bash
    amazshot capture screen                       # main display
    amazshot displays                             # JSON: id, frame, scale, main
    amazshot capture screen --display 2           # another display, id from `displays`
    ```

    ## Capture one window

    ```bash
    amazshot windows                              # JSON, frontmost first: id, app, title, frame
    amazshot capture window --app Safari          # frontmost window of an app (name match)
    amazshot capture window --id 4182             # exact window from `windows`
    amazshot capture window --app Simulator --shadow -o ~/Desktop/sim.png
    ```

    Window captures are pixel-perfect at Retina scale. Use them to check UI work
    instead of a full-screen shot.

    ## Capture a region

    ```bash
    amazshot capture rect 0,0,800,600             # x,y,width,height in points, top-left of main display
    amazshot capture area                         # the user drags a selection; waits up to 5 minutes
    ```

    Use `capture area` only when the user should choose the region. It returns
    "Cancelled" if they press Esc.

    ## Work with an image

    ```bash
    amazshot edit /path/to/image.png              # open in the editor for the user to annotate
    amazshot pin /path/to/image.png               # float it above every window
    amazshot upload /path/to/image.png            # upload to Amazshot Cloud or the user's bucket, prints the URL
    ```

    `upload` only works when the user connected Amazshot Cloud or set up a bucket in Amazshot → Settings → Upload.
    On Amazshot Cloud, an upload past the user's link limit replaces their oldest link. The command then prints a note on stderr; tell the user.
    Add `--copy` to any capture or upload to also put the result on the clipboard.

    ## Rules

    - Screenshots can contain private data. Capture only what the task needs, and
      prefer a single window over the whole screen.
    - Do not upload an image unless the user asked for a link or for sharing.
    - Pass `-o FILE` when the user wants the image kept; otherwise it goes to a
      temporary folder.
    """
}
