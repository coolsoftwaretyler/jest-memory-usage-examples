import { render } from "@testing-library/react-native"

import { DelayedContent } from "./DelayedContent"
import { ThemeProvider } from "../theme/context"

describe("DelayedContent", () => {
  it("should show content after delay", async () => {
    const { findByText } = render(
      <ThemeProvider>
        <DelayedContent />
      </ThemeProvider>,
    )

    // Component shows "Content loaded!" after 4 seconds
    // findByText default timeout is 5 seconds (1 second margin)
    // Under memory pressure, the timer + React updates take longer
    // causing this to timeout and fail
    const content = await findByText("Content loaded!", {}, { timeout: 5000 })
    expect(content).toBeDefined()
  })
})
