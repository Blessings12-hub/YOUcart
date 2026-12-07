import { StyleSheet, View } from 'react-native';
import { WebView, type WebViewMessageEvent } from 'react-native-webview';

import { parseWidgetMessage, siteKey, widgetHtml, type CaptchaAction } from '../domain/turnstile';

// Phone version: the Cloudflare check runs inside a small WebView. The page address is your website's address, because
// Turnstile only works on the websites listed on the widget (EXPO_PUBLIC_WEB_URL must be one of them).
type Props = { action: CaptchaAction; onToken: (token: string | null) => void; onError?: (code: string) => void };

export function TurnstileWidget({ action, onToken, onError }: Props) {
  const key = siteKey();
  if (!key) return null;
  const html = widgetHtml(key, action);
  const base = (process.env.EXPO_PUBLIC_WEB_URL ?? '').trim() || undefined;

  function onMessage(event: WebViewMessageEvent) {
    const msg = parseWidgetMessage(event.nativeEvent.data);
    if (!msg) return;
    onToken(msg.type === 'token' ? msg.token : null);
    if (msg.type === 'error') onError?.(msg.code ?? '');
  }

  return (
    <View style={styles.box} accessibilityLabel="Security check">
      <WebView
        originWhitelist={['https://*', 'about:blank']}
        source={{ html, baseUrl: base }}
        onMessage={onMessage}
        javaScriptEnabled
        scrollEnabled={false}
        style={styles.web}
        onShouldStartLoadWithRequest={(req) => req.url === 'about:blank' || req.url.startsWith('https://challenges.cloudflare.com/') || req.url === base || req.url.startsWith(`${base ?? 'https://invalid.invalid'}`)}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  box: { height: 72, alignItems: 'stretch', justifyContent: 'center' },
  web: { backgroundColor: 'transparent' },
});
