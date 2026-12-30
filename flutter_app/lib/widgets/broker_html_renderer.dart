// ── broker_html_renderer.dart ─────────────────────────────────────────────────
//
// Renders the structured HTML used in broker_help_content.dart as native
// Flutter widgets — no third-party html-rendering package needed.
//
// Supported tags:
//   <ol> / <li>              numbered step list
//   <strong>                 bold title inside a step
//   <em>                     italic muted text
//   <code>                   monospace teal chip
//   <a href="…">             teal underlined link, opens in browser
//   <br>                     treated as whitespace separator (not a blank line)
//   <div class="note">       amber info box
//   <div class="security">   teal security reminder box

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as htmlParser;
import 'package:url_launcher/url_launcher.dart';

class BrokerHtmlRenderer extends StatelessWidget {
  const BrokerHtmlRenderer({super.key, required this.htmlData});

  final String htmlData;

  @override
  Widget build(BuildContext context) {
    final document = htmlParser.parseFragment(htmlData);
    final widgets = <Widget>[];
    for (final node in document.nodes) {
      final w = _renderNode(node);
      if (w != null) widgets.add(w);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: widgets,
    );
  }

  // ── Top-level dispatcher ───────────────────────────────────────────────────

  Widget? _renderNode(dom.Node node) {
    if (node is dom.Element) {
      switch (node.localName) {
        case 'ol': return _renderOl(node);
        case 'ul': return _renderUl(node);
        case 'div': return _renderDiv(node);
        case 'p':  return _renderBlock(node);
        default:
          final spans = _inlineSpans(node.nodes);
          if (spans.isEmpty) return null;
          return Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text.rich(TextSpan(children: spans, style: _bodyStyle)),
          );
      }
    }
    if (node is dom.Text) {
      final t = _normalise(node.text);
      if (t.isEmpty) return null;
      return Text(t, style: _bodyStyle);
    }
    return null;
  }

  // ── <ol> numbered steps ────────────────────────────────────────────────────

  Widget _renderOl(dom.Element ol) {
    final items = ol.children.where((e) => e.localName == 'li').toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < items.length; i++)
          _renderNumberedLi(items[i], i + 1),
      ],
    );
  }

  Widget _renderNumberedLi(dom.Element li, int index) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Teal numbered circle
          Container(
            width: 22,
            height: 22,
            margin: const EdgeInsets.only(top: 1, right: 10),
            decoration: const BoxDecoration(
              color: Color(0xFF087F83),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              '$index',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: Colors.white,
                height: 1,
              ),
            ),
          ),
          Expanded(child: _renderLiContent(li)),
        ],
      ),
    );
  }

  // ── <ul> bullet list ───────────────────────────────────────────────────────

  Widget _renderUl(dom.Element ul) {
    final items = ul.children.where((e) => e.localName == 'li').toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final li in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 5, right: 8),
                  child: CircleAvatar(
                    radius: 3,
                    backgroundColor: Color(0xFF087F83),
                  ),
                ),
                Expanded(child: _renderLiContent(li)),
              ],
            ),
          ),
      ],
    );
  }

  // ── Li content: bold title on its own line, then body ─────────────────────
  //
  // The HTML pattern is:  <strong>Title</strong><br> body text ...
  //
  // We separate the <strong> heading (if it's the first meaningful child) from
  // the rest so the title always sits on its own visual line above the body,
  // regardless of how the browser would normally flow inline content.

  Widget _renderLiContent(dom.Element li) {
    final children = li.nodes.toList();

    // Find the leading <strong> (the step title), if present.
    dom.Element? titleEl;
    int bodyStart = 0;
    for (var i = 0; i < children.length; i++) {
      final n = children[i];
      if (n is dom.Text && _normalise(n.text).isEmpty) continue; // skip whitespace
      if (n is dom.Element && n.localName == 'strong') {
        titleEl = n;
        bodyStart = i + 1;
      }
      break; // stop after the first non-whitespace node
    }

    // Collect body spans: everything after the title (and any leading <br>).
    final bodyNodes = children.sublist(bodyStart);
    // Skip a leading <br> that immediately follows the <strong> title.
    final bodySpans = _inlineSpans(
      bodyNodes.skipWhile((n) => n is dom.Element && n.localName == 'br'),
    );

    if (titleEl == null) {
      // No bold title — render everything inline.
      return Text.rich(
        TextSpan(children: _inlineSpans(children), style: _bodyStyle),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Bold step title
        Text(
          titleEl.text.trim(),
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            color: Color(0xFF14253C),
            height: 1.4,
          ),
        ),
        if (bodySpans.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text.rich(
            TextSpan(children: bodySpans, style: _bodyStyle),
          ),
        ],
      ],
    );
  }

  // ── <div class="note|security"> ───────────────────────────────────────────

  Widget _renderDiv(dom.Element div) {
    final cls = div.attributes['class'] ?? '';
    if (cls == 'note') {
      return _InfoBox(
        spans: _inlineSpans(div.nodes),
        color: const Color(0xFFFFFBEB),
        borderColor: const Color(0xFFFBBF24),
        textColor: const Color(0xFF78350F),
      );
    }
    if (cls == 'security') {
      return _InfoBox(
        spans: _inlineSpans(div.nodes),
        color: const Color(0xFFE0F3F1),
        borderColor: const Color(0xFFB2D8D3),
        textColor: const Color(0xFF087F59),
      );
    }
    return _renderBlock(div);
  }

  // ── Generic block ──────────────────────────────────────────────────────────

  Widget _renderBlock(dom.Element el) {
    final spans = _inlineSpans(el.nodes);
    if (spans.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text.rich(TextSpan(children: spans, style: _bodyStyle)),
    );
  }

  // ── Inline span builder ────────────────────────────────────────────────────

  List<InlineSpan> _inlineSpans(Iterable<dom.Node> nodes) {
    final spans = <InlineSpan>[];
    for (final node in nodes) {
      if (node is dom.Text) {
        final t = _normalise(node.text);
        if (t.isEmpty) continue;
        spans.add(TextSpan(text: t));
      } else if (node is dom.Element) {
        switch (node.localName) {
          case 'strong':
            spans.add(TextSpan(
              children: _inlineSpans(node.nodes),
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: Color(0xFF14253C),
              ),
            ));
          case 'em':
            spans.add(TextSpan(
              children: _inlineSpans(node.nodes),
              style: const TextStyle(
                fontStyle: FontStyle.italic,
                color: Color(0xFF52647B),
              ),
            ));
          case 'code':
            spans.add(WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 1),
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: const Color(0xFFE3F4F3),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  node.text,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    color: Color(0xFF087F83),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ));
          case 'a':
            final href = node.attributes['href'];
            spans.add(_linkSpan(node.text.trim(), href));
          case 'br':
            // <br> inside body text → single space, not a blank line.
            // A blank line comes from a new <li> row, not from <br>.
            spans.add(const TextSpan(text: ' '));
          default:
            spans.addAll(_inlineSpans(node.nodes));
        }
      }
    }
    return spans;
  }

  // ── Link ───────────────────────────────────────────────────────────────────

  InlineSpan _linkSpan(String text, String? href) {
    if (href == null || href.isEmpty) {
      return TextSpan(text: text, style: _linkStyle);
    }
    return TextSpan(
      text: text,
      style: _linkStyle,
      recognizer: TapGestureRecognizer()
        ..onTap = () async {
          final uri = Uri.tryParse(href);
          if (uri != null && await canLaunchUrl(uri)) {
            await launchUrl(uri, mode: LaunchMode.externalApplication);
          }
        },
    );
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  /// Collapses all whitespace (including newlines) into single spaces and trims.
  static String _normalise(String s) =>
      s.replaceAll(RegExp(r'\s+'), ' ').trim();

  static const TextStyle _bodyStyle = TextStyle(
    fontSize: 12,
    color: Color(0xFF52647B),
    height: 1.55,
  );

  static const TextStyle _linkStyle = TextStyle(
    fontSize: 12,
    color: Color(0xFF087F83),
    decoration: TextDecoration.underline,
    decorationColor: Color(0xFF087F83),
    height: 1.55,
  );
}

// ── _InfoBox ───────────────────────────────────────────────────────────────────

class _InfoBox extends StatelessWidget {
  const _InfoBox({
    required this.spans,
    required this.color,
    required this.borderColor,
    required this.textColor,
  });

  final List<InlineSpan> spans;
  final Color color, borderColor, textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: borderColor),
      ),
      child: Text.rich(
        TextSpan(
          children: spans,
          style: TextStyle(fontSize: 11, color: textColor, height: 1.4),
        ),
      ),
    );
  }
}
