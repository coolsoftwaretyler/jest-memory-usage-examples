import { useEffect, useState } from "react"
import { View } from "react-native"

import { Text } from "./Text"

export function DelayedContent() {
  const [showContent, setShowContent] = useState(false)

  useEffect(() => {
    const timer = setTimeout(() => {
      setShowContent(true)
    }, 4000) // 4 second delay
    return () => clearTimeout(timer)
  }, [])

  return (
    <View>
      <Text>Loading...</Text>
      {showContent && <Text>Content loaded!</Text>}
    </View>
  )
}
