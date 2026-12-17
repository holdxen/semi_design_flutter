// GENERATED FILE - do not edit by hand.
//
// Source: the upstream default HTML data provider
// (`@vscode/web-custom-data` via
// `vscode-html-languageservice/languageFacts/data/webCustomData.js`) and
// the `htmlEntities` table, captured from the Monaco 0.57 checkout into
// `test/monaco/languages/html/reference/upstream_html_reference.json`.
//
// Regenerate with:
//   node test/monaco/languages/html/tools/capture_upstream.mjs
//   node test/monaco/languages/html/tools/generate_html_language_data.mjs
//
// The generated table is the exact upstream content: completion/hover
// documentation is produced by `html_documentation.dart` from these
// descriptions and references, and the data test compares every entry
// (name/description hash/references/order) with the captured reference.

import 'html_data.dart';

/// Default provider tags (`HTMLDataProvider.provideTags()`, upstream order).
const List<HtmlTagData> htmlTags = <HtmlTagData>[
  HtmlTagData('html',
    description: HtmlMarkupContent(
      'markdown',
      'The html element represents the root of an HTML document.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('manifest',
        description: HtmlMarkupContent(
          'markdown',
          'Specifies the URI of a resource manifest indicating resources that shoul'
            'd be cached locally. See [Using the application cache](https://developer'
            '.mozilla.org/en-US/docs/Web/HTML/Using_the_application_cache) for detail'
            's.',
        ),
      ),
      HtmlAttributeData('version',
        description: HtmlMarkupContent(
          'markdown',
          'Specifies the version of the HTML [Document Type Definition](https://dev'
            'eloper.mozilla.org/en-US/docs/Glossary/DTD "Document Type Definition: In'
            ' HTML, the doctype is the required "<!DOCTYPE html>" preamble found at t'
            'he top of all documents. Its sole purpose is to prevent a browser from s'
            'witching into so-called “quirks mode” when rendering a document; that is'
            ', the "<!DOCTYPE html>" doctype ensures that the browser makes a best-ef'
            'fort attempt at following the relevant specifications, rather than using'
            ' a different rendering mode that is incompatible with some specification'
            's.") that governs the current document. This attribute is not needed, be'
            'cause it is redundant with the version information in the document type '
            'declaration.',
        ),
      ),
      HtmlAttributeData('xmlns',
        description: HtmlMarkupContent(
          'markdown',
          'Specifies the XML Namespace of the document. Default value is `"http://w'
            'ww.w3.org/1999/xhtml"`. This is required in documents parsed with XML pa'
            'rsers, and optional in text/html documents.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/html'),
    ],
  ),
  HtmlTagData('head',
    description: HtmlMarkupContent(
      'markdown',
      'The head element represents a collection of metadata for the Document.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('profile',
        description: HtmlMarkupContent(
          'markdown',
          'The URIs of one or more metadata profiles, separated by white space.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/head'),
    ],
  ),
  HtmlTagData('title',
    description: HtmlMarkupContent(
      'markdown',
      'The title element represents the document\'s title or name. Authors shou'
        'ld use titles that identify their documents even when they are used out '
        'of context, for example in a user\'s history or bookmarks, or in search '
        'results. The document\'s title is often different from its first heading'
        ', since the first heading does not have to stand alone when taken out of'
        ' context.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/title'),
    ],
  ),
  HtmlTagData('base',
    isVoid: true,
    description: HtmlMarkupContent(
      'markdown',
      'The base element allows authors to specify the document base URL for the'
        ' purposes of resolving relative URLs, and the name of the default browsi'
        'ng context for the purposes of following hyperlinks. The element does no'
        't represent any content beyond this information.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('href',
        description: HtmlMarkupContent(
          'markdown',
          'The base URL to be used throughout the document for relative URL address'
            'es. If this attribute is specified, this element must come before any ot'
            'her elements with attributes whose values are URLs. Absolute and relativ'
            'e URLs are allowed.',
        ),
      ),
      HtmlAttributeData('target',
        description: HtmlMarkupContent(
          'markdown',
          'A name or keyword indicating the default location to display the result '
            'when hyperlinks or forms cause navigation, for elements that do not have'
            ' an explicit target reference. It is a name of, or keyword for, a _brows'
            'ing context_ (for example: tab, window, or inline frame). The following '
            'keywords have special meanings:\n\n*   `_self`: Load the result into the'
            ' same browsing context as the current one. This value is the default if '
            'the attribute is not specified.\n*   `_blank`: Load the result into a ne'
            'w unnamed browsing context.\n*   `_parent`: Load the result into the par'
            'ent browsing context of the current one. If there is no parent, this opt'
            'ion behaves the same way as `_self`.\n*   `_top`: Load the result into t'
            'he top-level browsing context (that is, the browsing context that is an '
            'ancestor of the current one, and has no parent). If there is no parent, '
            'this option behaves the same way as `_self`.\n\nIf this attribute is spe'
            'cified, this element must come before any other elements with attributes'
            ' whose values are URLs.',
        ),
        valueSet: 'target',
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/base'),
    ],
  ),
  HtmlTagData('link',
    isVoid: true,
    description: HtmlMarkupContent(
      'markdown',
      'The link element allows authors to link their document to other resource'
        's.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('href',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute specifies the [URL](https://developer.mozilla.org/en-US/d'
            'ocs/Glossary/URL "URL: Uniform Resource Locator (URL) is a text string s'
            'pecifying where a resource can be found on the Internet.") of the linked'
            ' resource. A URL can be absolute or relative.',
        ),
      ),
      HtmlAttributeData('crossorigin',
        description: HtmlMarkupContent(
          'markdown',
          'This enumerated attribute indicates whether [CORS](https://developer.moz'
            'illa.org/en-US/docs/Glossary/CORS "CORS: CORS (Cross-Origin Resource Sha'
            'ring) is a system, consisting of transmitting HTTP headers, that determi'
            'nes whether browsers block frontend JavaScript code from accessing respo'
            'nses for cross-origin requests.") must be used when fetching the resourc'
            'e. [CORS-enabled images](https://developer.mozilla.org/en-US/docs/Web/HT'
            'ML/CORS_Enabled_Image) can be reused in the [`<canvas>`](https://develop'
            'er.mozilla.org/en-US/docs/Web/HTML/Element/canvas "Use the HTML <canvas>'
            ' element with either the canvas scripting API or the WebGL API to draw g'
            'raphics and animations.") element without being _tainted_. The allowed v'
            'alues are:\n\n`anonymous`\n\nA cross-origin request (i.e. with an [`Orig'
            'in`](https://developer.mozilla.org/en-US/docs/Web/HTTP/Headers/Origin "T'
            'he Origin request header indicates where a fetch originates from. It doe'
            'sn\'t include any path information, but only the server name. It is sent'
            ' with CORS requests, as well as with POST requests. It is similar to the'
            ' Referer header, but, unlike this header, it doesn\'t disclose the whole'
            ' path.") HTTP header) is performed, but no credential is sent (i.e. no c'
            'ookie, X.509 certificate, or HTTP Basic authentication). If the server d'
            'oes not give credentials to the origin site (by not setting the [`Access'
            '-Control-Allow-Origin`](https://developer.mozilla.org/en-US/docs/Web/HTT'
            'P/Headers/Access-Control-Allow-Origin "The Access-Control-Allow-Origin r'
            'esponse header indicates whether the response can be shared with request'
            'ing code from the given origin.") HTTP header) the image will be tainted'
            ' and its usage restricted.\n\n`use-credentials`\n\nA cross-origin reques'
            't (i.e. with an `Origin` HTTP header) is performed along with a credenti'
            'al sent (i.e. a cookie, certificate, and/or HTTP Basic authentication is'
            ' performed). If the server does not give credentials to the origin site '
            '(through [`Access-Control-Allow-Credentials`](https://developer.mozilla.'
            'org/en-US/docs/Web/HTTP/Headers/Access-Control-Allow-Credentials "The Ac'
            'cess-Control-Allow-Credentials response header tells browsers whether to'
            ' expose the response to frontend JavaScript code when the request\'s cre'
            'dentials mode (Request.credentials) is "include".") HTTP header), the re'
            'source will be _tainted_ and its usage restricted.\n\nIf the attribute i'
            's not present, the resource is fetched without a [CORS](https://develope'
            'r.mozilla.org/en-US/docs/Glossary/CORS "CORS: CORS (Cross-Origin Resourc'
            'e Sharing) is a system, consisting of transmitting HTTP headers, that de'
            'termines whether browsers block frontend JavaScript code from accessing '
            'responses for cross-origin requests.") request (i.e. without sending the'
            ' `Origin` HTTP header), preventing its non-tainted usage. If invalid, it'
            ' is handled as if the enumerated keyword **anonymous** was used. See [CO'
            'RS settings attributes](https://developer.mozilla.org/en-US/docs/Web/HTM'
            'L/CORS_settings_attributes) for additional information.',
        ),
        valueSet: 'xo',
      ),
      HtmlAttributeData('rel',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute names a relationship of the linked document to the curren'
            't document. The attribute must be a space-separated list of the [link ty'
            'pes values](https://developer.mozilla.org/en-US/docs/Web/HTML/Link_types'
            ').',
        ),
      ),
      HtmlAttributeData('media',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute specifies the media that the linked resource applies to. '
            'Its value must be a media type / [media query](https://developer.mozilla'
            '.org/en-US/docs/Web/CSS/Media_queries). This attribute is mainly useful '
            'when linking to external stylesheets — it allows the user agent to pick '
            'the best adapted one for the device it runs on.\n\n**Notes:**\n\n*   In '
            'HTML 4, this can only be a simple white-space-separated list of media de'
            'scription literals, i.e., [media types and groups](https://developer.moz'
            'illa.org/en-US/docs/Web/CSS/@media), where defined and allowed as values'
            ' for this attribute, such as `print`, `screen`, `aural`, `braille`. HTML'
            '5 extended this to any kind of [media queries](https://developer.mozilla'
            '.org/en-US/docs/Web/CSS/Media_queries), which are a superset of the allo'
            'wed values of HTML 4.\n*   Browsers not supporting [CSS3 Media Queries]('
            'https://developer.mozilla.org/en-US/docs/Web/CSS/Media_queries) won\'t n'
            'ecessarily recognize the adequate link; do not forget to set fallback li'
            'nks, the restricted set of media queries defined in HTML 4.',
        ),
      ),
      HtmlAttributeData('hreflang',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute indicates the language of the linked resource. It is pure'
            'ly advisory. Allowed values are determined by [BCP47](https://www.ietf.o'
            'rg/rfc/bcp/bcp47.txt). Use this attribute only if the [`href`](https://d'
            'eveloper.mozilla.org/en-US/docs/Web/HTML/Element/a#attr-href) attribute '
            'is present.',
        ),
      ),
      HtmlAttributeData('type',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute is used to define the type of the content linked to. The '
            'value of the attribute should be a MIME type such as **text/html**, **te'
            'xt/css**, and so on. The common use of this attribute is to define the t'
            'ype of stylesheet being referenced (such as **text/css**), but given tha'
            't CSS is the only stylesheet language used on the web, not only is it po'
            'ssible to omit the `type` attribute, but is actually now recommended pra'
            'ctice. It is also used on `rel="preload"` link types, to make sure the b'
            'rowser only downloads file types that it supports.',
        ),
      ),
      HtmlAttributeData('sizes',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute defines the sizes of the icons for visual media contained'
            ' in the resource. It must be present only if the [`rel`](https://develop'
            'er.mozilla.org/en-US/docs/Web/HTML/Element/link#attr-rel) contains a val'
            'ue of `icon` or a non-standard type such as Apple\'s `apple-touch-icon`.'
            ' It may have the following values:\n\n*   `any`, meaning that the icon c'
            'an be scaled to any size as it is in a vector format, like `image/svg+xm'
            'l`.\n*   a white-space separated list of sizes, each in the format `_<wi'
            'dth in pixels>_x_<height in pixels>_` or `_<width in pixels>_X_<height i'
            'n pixels>_`. Each of these sizes must be contained in the resource.\n\n*'
            '*Note:** Most icon formats are only able to store one single icon; there'
            'fore most of the time the [`sizes`](https://developer.mozilla.org/en-US/'
            'docs/Web/HTML/Global_attributes#attr-sizes) contains only one entry. MS'
            '\'s ICO format does, as well as Apple\'s ICNS. ICO is more ubiquitous; y'
            'ou should definitely use it.',
        ),
      ),
      HtmlAttributeData('as',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute is only used when `rel="preload"` or `rel="prefetch"` has'
            ' been set on the `<link>` element. It specifies the type of content bein'
            'g loaded by the `<link>`, which is necessary for content prioritization,'
            ' request matching, application of correct [content security policy](http'
            's://developer.mozilla.org/en-US/docs/Web/HTTP/CSP), and setting of corre'
            'ct [`Accept`](https://developer.mozilla.org/en-US/docs/Web/HTTP/Headers/'
            'Accept "The Accept request HTTP header advertises which content types, e'
            'xpressed as MIME types, the client is able to understand. Using content '
            'negotiation, the server then selects one of the proposals, uses it and i'
            'nforms the client of its choice with the Content-Type response header. B'
            'rowsers set adequate values for this header depending on the context whe'
            're the request is done: when fetching a CSS stylesheet a different value'
            ' is set for the request than when fetching an image, video or a script."'
            ') request header.',
        ),
      ),
      HtmlAttributeData('importance',
        description: HtmlMarkupContent(
          'markdown',
          'Indicates the relative importance of the resource. Priority hints are de'
            'legated using the values:',
        ),
      ),
      HtmlAttributeData('importance',
        description: HtmlMarkupContent(
          'markdown',
          '**`auto`**: Indicates **no preference**. The browser may use its own heu'
            'ristics to decide the priority of the resource.\n\n**`high`**: Indicates'
            ' to the browser that the resource is of **high** priority.\n\n**`low`**:'
            ' Indicates to the browser that the resource is of **low** priority.\n\n*'
            '*Note:** The `importance` attribute may only be used for the `<link>` el'
            'ement if `rel="preload"` or `rel="prefetch"` is present.',
        ),
      ),
      HtmlAttributeData('integrity',
        description: HtmlMarkupContent(
          'markdown',
          'Contains inline metadata — a base64-encoded cryptographic hash of the re'
            'source (file) you’re telling the browser to fetch. The browser can use t'
            'his to verify that the fetched resource has been delivered free of unexp'
            'ected manipulation. See [Subresource Integrity](https://developer.mozill'
            'a.org/en-US/docs/Web/Security/Subresource_Integrity).',
        ),
      ),
      HtmlAttributeData('referrerpolicy',
        description: HtmlMarkupContent(
          'markdown',
          'A string indicating which referrer to use when fetching the resource:\n'
            '\n*   `no-referrer` means that the [`Referer`](https://developer.mozilla'
            '.org/en-US/docs/Web/HTTP/Headers/Referer "The Referer request header con'
            'tains the address of the previous web page from which a link to the curr'
            'ently requested page was followed. The Referer header allows servers to '
            'identify where people are visiting them from and may use that data for a'
            'nalytics, logging, or optimized caching, for example.") header will not '
            'be sent.\n*   `no-referrer-when-downgrade` means that no [`Referer`](htt'
            'ps://developer.mozilla.org/en-US/docs/Web/HTTP/Headers/Referer "The Refe'
            'rer request header contains the address of the previous web page from wh'
            'ich a link to the currently requested page was followed. The Referer hea'
            'der allows servers to identify where people are visiting them from and m'
            'ay use that data for analytics, logging, or optimized caching, for examp'
            'le.") header will be sent when navigating to an origin without TLS (HTTP'
            'S). This is a user agent’s default behavior, if no policy is otherwise s'
            'pecified.\n*   `origin` means that the referrer will be the origin of th'
            'e page, which is roughly the scheme, the host, and the port.\n*   `origi'
            'n-when-cross-origin` means that navigating to other origins will be limi'
            'ted to the scheme, the host, and the port, while navigating on the same '
            'origin will include the referrer\'s path.\n*   `unsafe-url` means that t'
            'he referrer will include the origin and the path (but not the fragment, '
            'password, or username). This case is unsafe because it can leak origins '
            'and paths from TLS-protected resources to insecure origins.',
        ),
      ),
      HtmlAttributeData('title',
        description: HtmlMarkupContent(
          'markdown',
          'The `title` attribute has special semantics on the `<link>` element. Whe'
            'n used on a `<link rel="stylesheet">` it defines a [preferred or an alte'
            'rnate stylesheet](https://developer.mozilla.org/en-US/docs/Web/CSS/Alter'
            'native_style_sheets). Incorrectly using it may [cause the stylesheet to '
            'be ignored](https://developer.mozilla.org/en-US/docs/Correctly_Using_Tit'
            'les_With_External_Stylesheets).',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/link'),
    ],
  ),
  HtmlTagData('meta',
    isVoid: true,
    description: HtmlMarkupContent(
      'markdown',
      'The meta element represents various kinds of metadata that cannot be exp'
        'ressed using the title, base, link, style, and script elements.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('name',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute defines the name of a piece of document-level metadata. I'
            't should not be set if one of the attributes [`itemprop`](https://develo'
            'per.mozilla.org/en-US/docs/Web/HTML/Global_attributes#attr-itemprop), [`'
            'http-equiv`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/m'
            'eta#attr-http-equiv) or [`charset`](https://developer.mozilla.org/en-US/'
            'docs/Web/HTML/Element/meta#attr-charset) is also set.\n\nThis metadata n'
            'ame is associated with the value contained by the [`content`](https://de'
            'veloper.mozilla.org/en-US/docs/Web/HTML/Element/meta#attr-content) attri'
            'bute. The possible values for the name attribute are:\n\n*   `applicatio'
            'n-name` which defines the name of the application running in the web pag'
            'e.\n    \n    **Note:**\n    \n    *   Browsers may use this to identify'
            ' the application. It is different from the [`<title>`](https://developer'
            '.mozilla.org/en-US/docs/Web/HTML/Element/title "The HTML Title element ('
            '<title>) defines the document\'s title that is shown in a browser\'s tit'
            'le bar or a page\'s tab.") element, which usually contain the applicatio'
            'n name, but may also contain information like the document name or a sta'
            'tus.\n    *   Simple web pages shouldn\'t define an application-name.\n '
            '   \n*   `author` which defines the name of the document\'s author.\n*  '
            ' `description` which contains a short and accurate summary of the conten'
            't of the page. Several browsers, like Firefox and Opera, use this as the'
            ' default description of bookmarked pages.\n*   `generator` which contain'
            's the identifier of the software that generated the page.\n*   `keywords'
            '` which contains words relevant to the page\'s content separated by comm'
            'as.\n*   `referrer` which controls the [`Referer` HTTP header](https://d'
            'eveloper.mozilla.org/en-US/docs/Web/HTTP/Headers/Referer) attached to re'
            'quests sent from the document:\n    \n    Values for the `content` attri'
            'bute of `<meta name="referrer">`\n    \n    `no-referrer`\n    \n    Do '
            'not send a HTTP `Referrer` header.\n    \n    `origin`\n    \n    Send t'
            'he [origin](https://developer.mozilla.org/en-US/docs/Glossary/Origin) of'
            ' the document.\n    \n    `no-referrer-when-downgrade`\n    \n    Send t'
            'he [origin](https://developer.mozilla.org/en-US/docs/Glossary/Origin) as'
            ' a referrer to URLs as secure as the current page, (https→https), but do'
            'es not send a referrer to less secure URLs (https→http). This is the def'
            'ault behaviour.\n    \n    `origin-when-cross-origin`\n    \n    Send th'
            'e full URL (stripped of parameters) for same-origin requests, but only s'
            'end the [origin](https://developer.mozilla.org/en-US/docs/Glossary/Origi'
            'n) for other cases.\n    \n    `same-origin`\n    \n    A referrer will '
            'be sent for [same-site origins](https://developer.mozilla.org/en-US/docs'
            '/Web/Security/Same-origin_policy), but cross-origin requests will contai'
            'n no referrer information.\n    \n    `strict-origin`\n    \n    Only se'
            'nd the origin of the document as the referrer to a-priori as-much-secure'
            ' destination (HTTPS->HTTPS), but don\'t send it to a less secure destina'
            'tion (HTTPS->HTTP).\n    \n    `strict-origin-when-cross-origin`\n    \n'
            '    Send a full URL when performing a same-origin request, only send the'
            ' origin of the document to a-priori as-much-secure destination (HTTPS->H'
            'TTPS), and send no header to a less secure destination (HTTPS->HTTP).\n '
            '   \n    `unsafe-URL`\n    \n    Send the full URL (stripped of paramete'
            'rs) for same-origin or cross-origin requests.\n    \n    **Notes:**\n   '
            ' \n    *   Some browsers support the deprecated values of `always`, `def'
            'ault`, and `never` for referrer.\n    *   Dynamically inserting `<meta n'
            'ame="referrer">` (with [`document.write`](https://developer.mozilla.org/'
            'en-US/docs/Web/API/Document/write) or [`appendChild`](https://developer.'
            'mozilla.org/en-US/docs/Web/API/Node/appendChild)) makes the referrer beh'
            'aviour unpredictable.\n    *   When several conflicting policies are def'
            'ined, the no-referrer policy is applied.\n    \n\nThis attribute may als'
            'o have a value taken from the extended list defined on [WHATWG Wiki Meta'
            'Extensions page](https://wiki.whatwg.org/wiki/MetaExtensions). Although '
            'none have been formally accepted yet, a few commonly used names are:\n\n'
            '*   `creator` which defines the name of the creator of the document, suc'
            'h as an organization or institution. If there are more than one, several'
            ' [`<meta>`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/me'
            'ta "The HTML <meta> element represents metadata that cannot be represent'
            'ed by other HTML meta-related elements, like <base>, <link>, <script>, <'
            'style> or <title>.") elements should be used.\n*   `googlebot`, a synony'
            'm of `robots`, is only followed by Googlebot (the indexing crawler for G'
            'oogle).\n*   `publisher` which defines the name of the document\'s publi'
            'sher.\n*   `robots` which defines the behaviour that cooperative crawler'
            's, or "robots", should use with the page. It is a comma-separated list o'
            'f the values below:\n    \n    Values for the content of `<meta name="ro'
            'bots">`\n    \n    Value\n    \n    Description\n    \n    Used by\n    '
            '\n    `index`\n    \n    Allows the robot to index the page (default).\n'
            '    \n    All\n    \n    `noindex`\n    \n    Requests the robot to not '
            'index the page.\n    \n    All\n    \n    `follow`\n    \n    Allows the'
            ' robot to follow the links on the page (default).\n    \n    All\n    \n'
            '    `nofollow`\n    \n    Requests the robot to not follow the links on '
            'the page.\n    \n    All\n    \n    `none`\n    \n    Equivalent to `noi'
            'ndex, nofollow`\n    \n    [Google](https://support.google.com/webmaster'
            's/answer/79812)\n    \n    `noodp`\n    \n    Prevents using the [Open D'
            'irectory Project](https://www.dmoz.org/) description, if any, as the pag'
            'e description in search engine results.\n    \n    [Google](https://supp'
            'ort.google.com/webmasters/answer/35624#nodmoz), [Yahoo](https://help.yah'
            'oo.com/kb/search-for-desktop/meta-tags-robotstxt-yahoo-search-sln2213.ht'
            'ml#cont5), [Bing](https://www.bing.com/webmaster/help/which-robots-metat'
            'ags-does-bing-support-5198d240)\n    \n    `noarchive`\n    \n    Reques'
            'ts the search engine not to cache the page content.\n    \n    [Google]('
            'https://developers.google.com/webmasters/control-crawl-index/docs/robots'
            '_meta_tag#valid-indexing--serving-directives), [Yahoo](https://help.yaho'
            'o.com/kb/search-for-desktop/SLN2213.html), [Bing](https://www.bing.com/w'
            'ebmaster/help/which-robots-metatags-does-bing-support-5198d240)\n    \n '
            '   `nosnippet`\n    \n    Prevents displaying any description of the pag'
            'e in search engine results.\n    \n    [Google](https://developers.googl'
            'e.com/webmasters/control-crawl-index/docs/robots_meta_tag#valid-indexing'
            '--serving-directives), [Bing](https://www.bing.com/webmaster/help/which-'
            'robots-metatags-does-bing-support-5198d240)\n    \n    `noimageindex`\n '
            '   \n    Requests this page not to appear as the referring page of an in'
            'dexed image.\n    \n    [Google](https://developers.google.com/webmaster'
            's/control-crawl-index/docs/robots_meta_tag#valid-indexing--serving-direc'
            'tives)\n    \n    `nocache`\n    \n    Synonym of `noarchive`.\n    \n  '
            '  [Bing](https://www.bing.com/webmaster/help/which-robots-metatags-does-'
            'bing-support-5198d240)\n    \n    **Notes:**\n    \n    *   Only coopera'
            'tive robots follow these rules. Do not expect to prevent e-mail harveste'
            'rs with them.\n    *   The robot still needs to access the page in order'
            ' to read these rules. To prevent bandwidth consumption, use a _[robots.t'
            'xt](https://developer.mozilla.org/en-US/docs/Glossary/robots.txt "robots'
            '.txt: Robots.txt is a file which is usually placed in the root of any we'
            'bsite. It decides whether crawlers are permitted or forbidden access to '
            'the web site.")_ file.\n    *   If you want to remove a page, `noindex` '
            'will work, but only after the robot visits the page again. Ensure that t'
            'he `robots.txt` file is not preventing revisits.\n    *   Some values ar'
            'e mutually exclusive, like `index` and `noindex`, or `follow` and `nofol'
            'low`. In these cases the robot\'s behaviour is undefined and may vary be'
            'tween them.\n    *   Some crawler robots, like Google, Yahoo and Bing, s'
            'upport the same values for the HTTP header `X-Robots-Tag`; this allows n'
            'on-HTML documents like images to use these rules.\n    \n*   `slurp`, is'
            ' a synonym of `robots`, but only for Slurp - the crawler for Yahoo Searc'
            'h.\n*   `viewport`, which gives hints about the size of the initial size'
            ' of the [viewport](https://developer.mozilla.org/en-US/docs/Glossary/vie'
            'wport "viewport: A viewport represents a polygonal (normally rectangular'
            ') area in computer graphics that is currently being viewed. In web brows'
            'er terms, it refers to the part of the document you\'re viewing which is'
            ' currently visible in its window (or the screen, if the document is bein'
            'g viewed in full screen mode). Content outside the viewport is not visib'
            'le onscreen until scrolled into view."). Used by mobile devices only.\n '
            '   \n    Values for the content of `<meta name="viewport">`\n    \n    V'
            'alue\n    \n    Possible subvalues\n    \n    Description\n    \n    `wi'
            'dth`\n    \n    A positive integer number, or the text `device-width`\n '
            '   \n    Defines the pixel width of the viewport that you want the web s'
            'ite to be rendered at.\n    \n    `height`\n    \n    A positive integer'
            ', or the text `device-height`\n    \n    Defines the height of the viewp'
            'ort. Not used by any browser.\n    \n    `initial-scale`\n    \n    A po'
            'sitive number between `0.0` and `10.0`\n    \n    Defines the ratio betw'
            'een the device width (`device-width` in portrait mode or `device-height`'
            ' in landscape mode) and the viewport size.\n    \n    `maximum-scale`\n '
            '   \n    A positive number between `0.0` and `10.0`\n    \n    Defines t'
            'he maximum amount to zoom in. It must be greater or equal to the `minimu'
            'm-scale` or the behaviour is undefined. Browser settings can ignore this'
            ' rule and iOS10+ ignores it by default.\n    \n    `minimum-scale`\n    '
            '\n    A positive number between `0.0` and `10.0`\n    \n    Defines the '
            'minimum zoom level. It must be smaller or equal to the `maximum-scale` o'
            'r the behaviour is undefined. Browser settings can ignore this rule and '
            'iOS10+ ignores it by default.\n    \n    `user-scalable`\n    \n    `yes'
            '` or `no`\n    \n    If set to `no`, the user is not able to zoom in the'
            ' webpage. The default is `yes`. Browser settings can ignore this rule, a'
            'nd iOS10+ ignores it by default.\n    \n    Specification\n    \n    Sta'
            'tus\n    \n    Comment\n    \n    [CSS Device Adaptation  \n    The defi'
            'nition of \'<meta name="viewport">\' in that specification.](https://dra'
            'fts.csswg.org/css-device-adapt/#viewport-meta)\n    \n    Working Draft'
            '\n    \n    Non-normatively describes the Viewport META element\n    \n '
            '   See also: [`@viewport`](https://developer.mozilla.org/en-US/docs/Web/'
            'CSS/@viewport "The @viewport CSS at-rule lets you configure the viewport'
            ' through which the document is viewed. It\'s primarily used for mobile d'
            'evices, but is also used by desktop browsers that support features like '
            '"snap to edge" (such as Microsoft Edge).")\n    \n    **Notes:**\n    \n'
            '    *   Though unstandardized, this declaration is respected by most mob'
            'ile browsers due to de-facto dominance.\n    *   The default values may '
            'vary between devices and browsers.\n    *   To learn about this declarat'
            'ion in Firefox for Mobile, see [this article](https://developer.mozilla.'
            'org/en-US/docs/Mobile/Viewport_meta_tag "Mobile/Viewport meta tag").',
        ),
      ),
      HtmlAttributeData('http-equiv',
        description: HtmlMarkupContent(
          'markdown',
          'Defines a pragma directive. The attribute is named `**http-equiv**(alent'
            ')` because all the allowed values are names of particular HTTP headers:'
            '\n\n*   `"content-language"`  \n    Defines the default language of the '
            'page. It can be overridden by the [lang](https://developer.mozilla.org/e'
            'n-US/docs/Web/HTML/Global_attributes/lang) attribute on any element.\n  '
            '  \n    **Warning:** Do not use this value, as it is obsolete. Prefer th'
            'e `lang` attribute on the [`<html>`](https://developer.mozilla.org/en-US'
            '/docs/Web/HTML/Element/html "The HTML <html> element represents the root'
            ' (top-level element) of an HTML document, so it is also referred to as t'
            'he root element. All other elements must be descendants of this element.'
            '") element.\n    \n*   `"content-security-policy"`  \n    Allows page au'
            'thors to define a [content policy](https://developer.mozilla.org/en-US/d'
            'ocs/Web/Security/CSP/CSP_policy_directives) for the current page. Conten'
            't policies mostly specify allowed server origins and script endpoints wh'
            'ich help guard against cross-site scripting attacks.\n*   `"content-type'
            '"`  \n    Defines the [MIME type](https://developer.mozilla.org/en-US/do'
            'cs/Glossary/MIME_type) of the document, followed by its character encodi'
            'ng. It follows the same syntax as the HTTP `content-type` entity-header '
            'field, but as it is inside a HTML page, most values other than `text/htm'
            'l` are impossible. Therefore the valid syntax for its `content` is the s'
            'tring \'`text/html`\' followed by a character set with the following syn'
            'tax: \'`; charset=_IANAcharset_`\', where `IANAcharset` is the _preferre'
            'd MIME name_ for a character set as [defined by the IANA.](https://www.i'
            'ana.org/assignments/character-sets)\n    \n    **Warning:** Do not use t'
            'his value, as it is obsolete. Use the [`charset`](https://developer.mozi'
            'lla.org/en-US/docs/Web/HTML/Element/meta#attr-charset) attribute on the '
            '[`<meta>`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/met'
            'a "The HTML <meta> element represents metadata that cannot be represente'
            'd by other HTML meta-related elements, like <base>, <link>, <script>, <s'
            'tyle> or <title>.") element.\n    \n    **Note:** As [`<meta>`](https://'
            'developer.mozilla.org/en-US/docs/Web/HTML/Element/meta "The HTML <meta> '
            'element represents metadata that cannot be represented by other HTML met'
            'a-related elements, like <base>, <link>, <script>, <style> or <title>.")'
            ' can\'t change documents\' types in XHTML or HTML5\'s XHTML serializatio'
            'n, never set the MIME type to an XHTML MIME type with `<meta>`.\n    \n*'
            '   `"refresh"`  \n    This instruction specifies:\n    *   The number of'
            ' seconds until the page should be reloaded - only if the [`content`](htt'
            'ps://developer.mozilla.org/en-US/docs/Web/HTML/Element/meta#attr-content'
            ') attribute contains a positive integer.\n    *   The number of seconds '
            'until the page should redirect to another - only if the [`content`](http'
            's://developer.mozilla.org/en-US/docs/Web/HTML/Element/meta#attr-content)'
            ' attribute contains a positive integer followed by the string \'`;url=`'
            '\', and a valid URL.\n*   `"set-cookie"`  \n    Defines a [cookie](https'
            '://developer.mozilla.org/en-US/docs/cookie) for the page. Its content mu'
            'st follow the syntax defined in the [IETF HTTP Cookie Specification](htt'
            'ps://tools.ietf.org/html/draft-ietf-httpstate-cookie-14).\n    \n    **W'
            'arning:** Do not use this instruction, as it is obsolete. Use the HTTP h'
            'eader [`Set-Cookie`](https://developer.mozilla.org/en-US/docs/Web/HTTP/H'
            'eaders/Set-Cookie) instead.',
        ),
      ),
      HtmlAttributeData('content',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute contains the value for the [`http-equiv`](https://develop'
            'er.mozilla.org/en-US/docs/Web/HTML/Element/meta#attr-http-equiv) or [`na'
            'me`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/meta#attr'
            '-name) attribute, depending on which is used.',
        ),
      ),
      HtmlAttributeData('charset',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute declares the page\'s character encoding. It must contain '
            'a [standard IANA MIME name for character encodings](https://www.iana.org'
            '/assignments/character-sets). Although the standard doesn\'t request a s'
            'pecific encoding, it suggests:\n\n*   Authors are encouraged to use [`UT'
            'F-8`](https://developer.mozilla.org/en-US/docs/Glossary/UTF-8).\n*   Aut'
            'hors should not use ASCII-incompatible encodings to avoid security risk:'
            ' browsers not supporting them may interpret harmful content as HTML. Thi'
            's happens with the `JIS_C6226-1983`, `JIS_X0212-1990`, `HZ-GB-2312`, `JO'
            'HAB`, the ISO-2022 family and the EBCDIC family.\n\n**Note:** ASCII-inco'
            'mpatible encodings are those that don\'t map the 8-bit code points `0x20'
            '` to `0x7E` to the `0x0020` to `0x007E` Unicode code points)\n\n*   Auth'
            'ors **must not** use `CESU-8`, `UTF-7`, `BOCU-1` and/or `SCSU` as [cross'
            '-site scripting](https://developer.mozilla.org/en-US/docs/Glossary/Cross'
            '-site_scripting) attacks with these encodings have been demonstrated.\n*'
            '   Authors should not use `UTF-32` because not all HTML5 encoding algori'
            'thms can distinguish it from `UTF-16`.\n\n**Notes:**\n\n*   The declared'
            ' character encoding must match the one the page was saved with to avoid '
            'garbled characters and security holes.\n*   The [`<meta>`](https://devel'
            'oper.mozilla.org/en-US/docs/Web/HTML/Element/meta "The HTML <meta> eleme'
            'nt represents metadata that cannot be represented by other HTML meta-rel'
            'ated elements, like <base>, <link>, <script>, <style> or <title>.") elem'
            'ent declaring the encoding must be inside the [`<head>`](https://develop'
            'er.mozilla.org/en-US/docs/Web/HTML/Element/head "The HTML <head> element'
            ' provides general information (metadata) about the document, including i'
            'ts title and links to its scripts and style sheets.") element and **with'
            'in the first 1024 bytes** of the HTML as some browsers only look at thos'
            'e bytes before choosing an encoding.\n*   This [`<meta>`](https://develo'
            'per.mozilla.org/en-US/docs/Web/HTML/Element/meta "The HTML <meta> elemen'
            't represents metadata that cannot be represented by other HTML meta-rela'
            'ted elements, like <base>, <link>, <script>, <style> or <title>.") eleme'
            'nt is only one part of the [algorithm to determine a page\'s character s'
            'et](https://www.whatwg.org/specs/web-apps/current-work/multipage/parsing'
            '.html#encoding-sniffing-algorithm "Algorithm charset page"). The [`Conte'
            'nt-Type` header](https://developer.mozilla.org/en-US/docs/Web/HTTP/Heade'
            'rs/Content-Type) and any [Byte-Order Marks](https://developer.mozilla.or'
            'g/en-US/docs/Glossary/Byte-Order_Mark "The definition of that term (Byte'
            '-Order Marks) has not been written yet; please consider contributing it!'
            '") override this element.\n*   It is strongly recommended to define the '
            'character encoding. If a page\'s encoding is undefined, cross-scripting '
            'techniques are possible, such as the [`UTF-7` fallback cross-scripting t'
            'echnique](https://code.google.com/p/doctype-mirror/wiki/ArticleUtf7).\n*'
            '   The [`<meta>`](https://developer.mozilla.org/en-US/docs/Web/HTML/Elem'
            'ent/meta "The HTML <meta> element represents metadata that cannot be rep'
            'resented by other HTML meta-related elements, like <base>, <link>, <scri'
            'pt>, <style> or <title>.") element with a `charset` attribute is a synon'
            'ym for the pre-HTML5 `<meta http-equiv="Content-Type" content="text/html'
            '; charset=_IANAcharset_">`, where _`IANAcharset`_ contains the value of '
            'the equivalent [`charset`](https://developer.mozilla.org/en-US/docs/Web/'
            'HTML/Element/meta#attr-charset) attribute. This syntax is still allowed,'
            ' although no longer recommended.',
        ),
      ),
      HtmlAttributeData('scheme',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute defines the scheme in which metadata is described. A sche'
            'me is a context leading to the correct interpretations of the [`content`'
            '](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/meta#attr-co'
            'ntent) value, like a format.\n\n**Warning:** Do not use this value, as i'
            't is obsolete. There is no replacement as there was no real usage for it'
            '.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/meta'),
    ],
  ),
  HtmlTagData('style',
    description: HtmlMarkupContent(
      'markdown',
      'The style element allows authors to embed style information in their doc'
        'uments. The style element is one of several inputs to the styling proces'
        'sing model. The element does not represent content for the user.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('media',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute defines which media the style should be applied to. Its v'
            'alue is a [media query](https://developer.mozilla.org/en-US/docs/Web/Gui'
            'de/CSS/Media_queries), which defaults to `all` if the attribute is missi'
            'ng.',
        ),
      ),
      HtmlAttributeData('nonce',
        description: HtmlMarkupContent(
          'markdown',
          'A cryptographic nonce (number used once) used to whitelist inline styles'
            ' in a [style-src Content-Security-Policy](https://developer.mozilla.org/'
            'en-US/docs/Web/HTTP/Headers/Content-Security-Policy/style-src). The serv'
            'er must generate a unique nonce value each time it transmits a policy. I'
            't is critical to provide a nonce that cannot be guessed as bypassing a r'
            'esource’s policy is otherwise trivial.',
        ),
      ),
      HtmlAttributeData('type',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute defines the styling language as a MIME type (charset shou'
            'ld not be specified). This attribute is optional and defaults to `text/c'
            'ss` if it is not specified — there is very little reason to include this'
            ' in modern web documents.',
        ),
      ),
      HtmlAttributeData('scoped',
        valueSet: 'v',
      ),
      HtmlAttributeData('title',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute specifies [alternative style sheet](https://developer.moz'
            'illa.org/en-US/docs/Web/CSS/Alternative_style_sheets) sets.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/style'),
    ],
  ),
  HtmlTagData('body',
    description: HtmlMarkupContent(
      'markdown',
      'The body element represents the content of the document.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('onafterprint',
        description: HtmlMarkupContent(
          'markdown',
          'Function to call after the user has printed the document.',
        ),
      ),
      HtmlAttributeData('onbeforeprint',
        description: HtmlMarkupContent(
          'markdown',
          'Function to call when the user requests printing of the document.',
        ),
      ),
      HtmlAttributeData('onbeforeunload',
        description: HtmlMarkupContent(
          'markdown',
          'Function to call when the document is about to be unloaded.',
        ),
      ),
      HtmlAttributeData('onhashchange',
        description: HtmlMarkupContent(
          'markdown',
          'Function to call when the fragment identifier part (starting with the ha'
            'sh (`\'#\'`) character) of the document\'s current address has changed.',
        ),
      ),
      HtmlAttributeData('onlanguagechange',
        description: HtmlMarkupContent(
          'markdown',
          'Function to call when the preferred languages changed.',
        ),
      ),
      HtmlAttributeData('onmessage',
        description: HtmlMarkupContent(
          'markdown',
          'Function to call when the document has received a message.',
        ),
      ),
      HtmlAttributeData('onoffline',
        description: HtmlMarkupContent(
          'markdown',
          'Function to call when network communication has failed.',
        ),
      ),
      HtmlAttributeData('ononline',
        description: HtmlMarkupContent(
          'markdown',
          'Function to call when network communication has been restored.',
        ),
      ),
      HtmlAttributeData('onpagehide'),
      HtmlAttributeData('onpageshow'),
      HtmlAttributeData('onpopstate',
        description: HtmlMarkupContent(
          'markdown',
          'Function to call when the user has navigated session history.',
        ),
      ),
      HtmlAttributeData('onstorage',
        description: HtmlMarkupContent(
          'markdown',
          'Function to call when the storage area has changed.',
        ),
      ),
      HtmlAttributeData('onunload',
        description: HtmlMarkupContent(
          'markdown',
          'Function to call when the document is going away.',
        ),
      ),
      HtmlAttributeData('alink',
        description: HtmlMarkupContent(
          'markdown',
          'Color of text for hyperlinks when selected. _This method is non-conformi'
            'ng, use CSS [`color`](https://developer.mozilla.org/en-US/docs/Web/CSS/c'
            'olor "The color CSS property sets the foreground color value of an eleme'
            'nt\'s text and text decorations, and sets the currentcolor value.") prop'
            'erty in conjunction with the [`:active`](https://developer.mozilla.org/e'
            'n-US/docs/Web/CSS/:active "The :active CSS pseudo-class represents an el'
            'ement (such as a button) that is being activated by the user.") pseudo-c'
            'lass instead._',
        ),
      ),
      HtmlAttributeData('background',
        description: HtmlMarkupContent(
          'markdown',
          'URI of a image to use as a background. _This method is non-conforming, u'
            'se CSS [`background`](https://developer.mozilla.org/en-US/docs/Web/CSS/b'
            'ackground "The background shorthand CSS property sets all background sty'
            'le properties at once, such as color, image, origin and size, or repeat '
            'method.") property on the element instead._',
        ),
      ),
      HtmlAttributeData('bgcolor',
        description: HtmlMarkupContent(
          'markdown',
          'Background color for the document. _This method is non-conforming, use C'
            'SS [`background-color`](https://developer.mozilla.org/en-US/docs/Web/CSS'
            '/background-color "The background-color CSS property sets the background'
            ' color of an element.") property on the element instead._',
        ),
      ),
      HtmlAttributeData('bottommargin',
        description: HtmlMarkupContent(
          'markdown',
          'The margin of the bottom of the body. _This method is non-conforming, us'
            'e CSS [`margin-bottom`](https://developer.mozilla.org/en-US/docs/Web/CSS'
            '/margin-bottom "The margin-bottom CSS property sets the margin area on t'
            'he bottom of an element. A positive value places it farther from its nei'
            'ghbors, while a negative value places it closer.") property on the eleme'
            'nt instead._',
        ),
      ),
      HtmlAttributeData('leftmargin',
        description: HtmlMarkupContent(
          'markdown',
          'The margin of the left of the body. _This method is non-conforming, use '
            'CSS [`margin-left`](https://developer.mozilla.org/en-US/docs/Web/CSS/mar'
            'gin-left "The margin-left CSS property sets the margin area on the left '
            'side of an element. A positive value places it farther from its neighbor'
            's, while a negative value places it closer.") property on the element in'
            'stead._',
        ),
      ),
      HtmlAttributeData('link',
        description: HtmlMarkupContent(
          'markdown',
          'Color of text for unvisited hypertext links. _This method is non-conform'
            'ing, use CSS [`color`](https://developer.mozilla.org/en-US/docs/Web/CSS/'
            'color "The color CSS property sets the foreground color value of an elem'
            'ent\'s text and text decorations, and sets the currentcolor value.") pro'
            'perty in conjunction with the [`:link`](https://developer.mozilla.org/en'
            '-US/docs/Web/CSS/:link "The :link CSS pseudo-class represents an element'
            ' that has not yet been visited. It matches every unvisited <a>, <area>, '
            'or <link> element that has an href attribute.") pseudo-class instead._',
        ),
      ),
      HtmlAttributeData('onblur',
        description: HtmlMarkupContent(
          'markdown',
          'Function to call when the document loses focus.',
        ),
      ),
      HtmlAttributeData('onerror',
        description: HtmlMarkupContent(
          'markdown',
          'Function to call when the document fails to load properly.',
        ),
      ),
      HtmlAttributeData('onfocus',
        description: HtmlMarkupContent(
          'markdown',
          'Function to call when the document receives focus.',
        ),
      ),
      HtmlAttributeData('onload',
        description: HtmlMarkupContent(
          'markdown',
          'Function to call when the document has finished loading.',
        ),
      ),
      HtmlAttributeData('onredo',
        description: HtmlMarkupContent(
          'markdown',
          'Function to call when the user has moved forward in undo transaction his'
            'tory.',
        ),
      ),
      HtmlAttributeData('onresize',
        description: HtmlMarkupContent(
          'markdown',
          'Function to call when the document has been resized.',
        ),
      ),
      HtmlAttributeData('onundo',
        description: HtmlMarkupContent(
          'markdown',
          'Function to call when the user has moved backward in undo transaction hi'
            'story.',
        ),
      ),
      HtmlAttributeData('rightmargin',
        description: HtmlMarkupContent(
          'markdown',
          'The margin of the right of the body. _This method is non-conforming, use'
            ' CSS [`margin-right`](https://developer.mozilla.org/en-US/docs/Web/CSS/m'
            'argin-right "The margin-right CSS property sets the margin area on the r'
            'ight side of an element. A positive value places it farther from its nei'
            'ghbors, while a negative value places it closer.") property on the eleme'
            'nt instead._',
        ),
      ),
      HtmlAttributeData('text',
        description: HtmlMarkupContent(
          'markdown',
          'Foreground color of text. _This method is non-conforming, use CSS [`colo'
            'r`](https://developer.mozilla.org/en-US/docs/Web/CSS/color "The color CS'
            'S property sets the foreground color value of an element\'s text and tex'
            't decorations, and sets the currentcolor value.") property on the elemen'
            't instead._',
        ),
      ),
      HtmlAttributeData('topmargin',
        description: HtmlMarkupContent(
          'markdown',
          'The margin of the top of the body. _This method is non-conforming, use C'
            'SS [`margin-top`](https://developer.mozilla.org/en-US/docs/Web/CSS/margi'
            'n-top "The margin-top CSS property sets the margin area on the top of an'
            ' element. A positive value places it farther from its neighbors, while a'
            ' negative value places it closer.") property on the element instead._',
        ),
      ),
      HtmlAttributeData('vlink',
        description: HtmlMarkupContent(
          'markdown',
          'Color of text for visited hypertext links. _This method is non-conformin'
            'g, use CSS [`color`](https://developer.mozilla.org/en-US/docs/Web/CSS/co'
            'lor "The color CSS property sets the foreground color value of an elemen'
            't\'s text and text decorations, and sets the currentcolor value.") prope'
            'rty in conjunction with the [`:visited`](https://developer.mozilla.org/e'
            'n-US/docs/Web/CSS/:visited "The :visited CSS pseudo-class represents lin'
            'ks that the user has already visited. For privacy reasons, the styles th'
            'at can be modified using this selector are very limited.") pseudo-class '
            'instead._',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/body'),
    ],
  ),
  HtmlTagData('article',
    description: HtmlMarkupContent(
      'markdown',
      'The article element represents a complete, or self-contained, compositio'
        'n in a document, page, application, or site and that is, in principle, i'
        'ndependently distributable or reusable, e.g. in syndication. This could '
        'be a forum post, a magazine or newspaper article, a blog entry, a user-s'
        'ubmitted comment, an interactive widget or gadget, or any other independ'
        'ent item of content. Each article should be identified, typically by inc'
        'luding a heading (h1–h6 element) as a child of the article element.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/article'),
    ],
  ),
  HtmlTagData('section',
    description: HtmlMarkupContent(
      'markdown',
      'The section element represents a generic section of a document or applic'
        'ation. A section, in this context, is a thematic grouping of content. Ea'
        'ch section should be identified, typically by including a heading ( h1- '
        'h6 element) as a child of the section element.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/section'),
    ],
  ),
  HtmlTagData('nav',
    description: HtmlMarkupContent(
      'markdown',
      'The nav element represents a section of a page that links to other pages'
        ' or to parts within the page: a section with navigation links.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/nav'),
    ],
  ),
  HtmlTagData('aside',
    description: HtmlMarkupContent(
      'markdown',
      'The aside element represents a section of a page that consists of conten'
        't that is tangentially related to the content around the aside element, '
        'and which could be considered separate from that content. Such sections '
        'are often represented as sidebars in printed typography.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/aside'),
    ],
  ),
  HtmlTagData('h1',
    description: HtmlMarkupContent(
      'markdown',
      'The h1 element represents a section heading.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/Heading_Elements'),
    ],
  ),
  HtmlTagData('h2',
    description: HtmlMarkupContent(
      'markdown',
      'The h2 element represents a section heading.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/Heading_Elements'),
    ],
  ),
  HtmlTagData('h3',
    description: HtmlMarkupContent(
      'markdown',
      'The h3 element represents a section heading.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/Heading_Elements'),
    ],
  ),
  HtmlTagData('h4',
    description: HtmlMarkupContent(
      'markdown',
      'The h4 element represents a section heading.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/Heading_Elements'),
    ],
  ),
  HtmlTagData('h5',
    description: HtmlMarkupContent(
      'markdown',
      'The h5 element represents a section heading.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/Heading_Elements'),
    ],
  ),
  HtmlTagData('h6',
    description: HtmlMarkupContent(
      'markdown',
      'The h6 element represents a section heading.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/Heading_Elements'),
    ],
  ),
  HtmlTagData('header',
    description: HtmlMarkupContent(
      'markdown',
      'The header element represents introductory content for its nearest ances'
        'tor sectioning content or sectioning root element. A header typically co'
        'ntains a group of introductory or navigational aids. When the nearest an'
        'cestor sectioning content or sectioning root element is the body element'
        ', then it applies to the whole page.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/header'),
    ],
  ),
  HtmlTagData('footer',
    description: HtmlMarkupContent(
      'markdown',
      'The footer element represents a footer for its nearest ancestor sectioni'
        'ng content or sectioning root element. A footer typically contains infor'
        'mation about its section such as who wrote it, links to related document'
        's, copyright data, and the like.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/footer'),
    ],
  ),
  HtmlTagData('address',
    description: HtmlMarkupContent(
      'markdown',
      'The address element represents the contact information for its nearest a'
        'rticle or body element ancestor. If that is the body element, then the c'
        'ontact information applies to the document as a whole.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/address'),
    ],
  ),
  HtmlTagData('p',
    description: HtmlMarkupContent(
      'markdown',
      'The p element represents a paragraph.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/p'),
    ],
  ),
  HtmlTagData('hr',
    isVoid: true,
    description: HtmlMarkupContent(
      'markdown',
      'The hr element represents a paragraph-level thematic break, e.g. a scene'
        ' change in a story, or a transition to another topic within a section of'
        ' a reference book.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('align',
        description: HtmlMarkupContent(
          'markdown',
          'Sets the alignment of the rule on the page. If no value is specified, th'
            'e default value is `left`.',
        ),
      ),
      HtmlAttributeData('color',
        description: HtmlMarkupContent(
          'markdown',
          'Sets the color of the rule through color name or hexadecimal value.',
        ),
      ),
      HtmlAttributeData('noshade',
        description: HtmlMarkupContent(
          'markdown',
          'Sets the rule to have no shading.',
        ),
      ),
      HtmlAttributeData('size',
        description: HtmlMarkupContent(
          'markdown',
          'Sets the height, in pixels, of the rule.',
        ),
      ),
      HtmlAttributeData('width',
        description: HtmlMarkupContent(
          'markdown',
          'Sets the length of the rule on the page through a pixel or percentage va'
            'lue.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/hr'),
    ],
  ),
  HtmlTagData('pre',
    description: HtmlMarkupContent(
      'markdown',
      'The pre element represents a block of preformatted text, in which struct'
        'ure is represented by typographic conventions rather than by elements.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('cols',
        description: HtmlMarkupContent(
          'markdown',
          'Contains the _preferred_ count of characters that a line should have. It'
            ' was a non-standard synonym of [`width`](https://developer.mozilla.org/e'
            'n-US/docs/Web/HTML/Element/pre#attr-width). To achieve such an effect, u'
            'se CSS [`width`](https://developer.mozilla.org/en-US/docs/Web/CSS/width '
            '"The width CSS property sets an element\'s width. By default it sets the'
            ' width of the content area, but if box-sizing is set to border-box, it s'
            'ets the width of the border area.") instead.',
        ),
      ),
      HtmlAttributeData('width',
        description: HtmlMarkupContent(
          'markdown',
          'Contains the _preferred_ count of characters that a line should have. Th'
            'ough technically still implemented, this attribute has no visual effect;'
            ' to achieve such an effect, use CSS [`width`](https://developer.mozilla.'
            'org/en-US/docs/Web/CSS/width "The width CSS property sets an element\'s '
            'width. By default it sets the width of the content area, but if box-sizi'
            'ng is set to border-box, it sets the width of the border area.") instead'
            '.',
        ),
      ),
      HtmlAttributeData('wrap',
        description: HtmlMarkupContent(
          'markdown',
          'Is a _hint_ indicating how the overflow must happen. In modern browser t'
            'his hint is ignored and no visual effect results in its present; to achi'
            'eve such an effect, use CSS [`white-space`](https://developer.mozilla.or'
            'g/en-US/docs/Web/CSS/white-space "The white-space CSS property sets how '
            'white space inside an element is handled.") instead.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/pre'),
    ],
  ),
  HtmlTagData('blockquote',
    description: HtmlMarkupContent(
      'markdown',
      'The blockquote element represents content that is quoted from another so'
        'urce, optionally with a citation which must be within a footer or cite e'
        'lement, and optionally with in-line changes such as annotations and abbr'
        'eviations.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('cite',
        description: HtmlMarkupContent(
          'markdown',
          'A URL that designates a source document or message for the information q'
            'uoted. This attribute is intended to point to information explaining the'
            ' context or the reference for the quote.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/blockquote'),
    ],
  ),
  HtmlTagData('ol',
    description: HtmlMarkupContent(
      'markdown',
      'The ol element represents a list of items, where the items have been int'
        'entionally ordered, such that changing the order would change the meanin'
        'g of the document.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('reversed',
        description: HtmlMarkupContent(
          'markdown',
          'This Boolean attribute specifies that the items of the list are specifie'
            'd in reversed order.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('start',
        description: HtmlMarkupContent(
          'markdown',
          'This integer attribute specifies the start value for numbering the indiv'
            'idual list items. Although the ordering type of list elements might be R'
            'oman numerals, such as XXXI, or letters, the value of start is always re'
            'presented as a number. To start numbering elements from the letter "C", '
            'use `<ol start="3">`.\n\n**Note**: This attribute was deprecated in HTML'
            '4, but reintroduced in HTML5.',
        ),
      ),
      HtmlAttributeData('type',
        description: HtmlMarkupContent(
          'markdown',
          'Indicates the numbering type:\n\n*   `\'a\'` indicates lowercase letters'
            ',\n*   `\'A\'` indicates uppercase letters,\n*   `\'i\'` indicates lower'
            'case Roman numerals,\n*   `\'I\'` indicates uppercase Roman numerals,\n*'
            '   and `\'1\'` indicates numbers (default).\n\nThe type set is used for '
            'the entire list unless a different [`type`](https://developer.mozilla.or'
            'g/en-US/docs/Web/HTML/Element/li#attr-type) attribute is used within an '
            'enclosed [`<li>`](https://developer.mozilla.org/en-US/docs/Web/HTML/Elem'
            'ent/li "The HTML <li> element is used to represent an item in a list. It'
            ' must be contained in a parent element: an ordered list (<ol>), an unord'
            'ered list (<ul>), or a menu (<menu>). In menus and unordered lists, list'
            ' items are usually displayed using bullet points. In ordered lists, they'
            ' are usually displayed with an ascending counter on the left, such as a '
            'number or letter.") element.\n\n**Note:** This attribute was deprecated '
            'in HTML4, but reintroduced in HTML5.\n\nUnless the value of the list num'
            'ber matters (e.g. in legal or technical documents where items are to be '
            'referenced by their number/letter), the CSS [`list-style-type`](https://'
            'developer.mozilla.org/en-US/docs/Web/CSS/list-style-type "The list-style'
            '-type CSS property sets the marker (such as a disc, character, or custom'
            ' counter style) of a list item element.") property should be used instea'
            'd.',
        ),
        valueSet: 'lt',
      ),
      HtmlAttributeData('compact',
        description: HtmlMarkupContent(
          'markdown',
          'This Boolean attribute hints that the list should be rendered in a compa'
            'ct style. The interpretation of this attribute depends on the user agent'
            ' and it doesn\'t work in all browsers.\n\n**Warning:** Do not use this a'
            'ttribute, as it has been deprecated: the [`<ol>`](https://developer.mozi'
            'lla.org/en-US/docs/Web/HTML/Element/ol "The HTML <ol> element represents'
            ' an ordered list of items, typically rendered as a numbered list.") elem'
            'ent should be styled using [CSS](https://developer.mozilla.org/en-US/doc'
            's/CSS). To give an effect similar to the `compact` attribute, the [CSS]('
            'https://developer.mozilla.org/en-US/docs/CSS) property [`line-height`](h'
            'ttps://developer.mozilla.org/en-US/docs/Web/CSS/line-height "The line-he'
            'ight CSS property sets the amount of space used for lines, such as in te'
            'xt. On block-level elements, it specifies the minimum height of line box'
            'es within the element. On non-replaced inline elements, it specifies the'
            ' height that is used to calculate line box height.") can be used with a '
            'value of `80%`.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/ol'),
    ],
  ),
  HtmlTagData('ul',
    description: HtmlMarkupContent(
      'markdown',
      'The ul element represents a list of items, where the order of the items '
        'is not important — that is, where changing the order would not materiall'
        'y change the meaning of the document.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('compact',
        description: HtmlMarkupContent(
          'markdown',
          'This Boolean attribute hints that the list should be rendered in a compa'
            'ct style. The interpretation of this attribute depends on the user agent'
            ' and it doesn\'t work in all browsers.\n\n**Usage note: **Do not use thi'
            's attribute, as it has been deprecated: the [`<ul>`](https://developer.m'
            'ozilla.org/en-US/docs/Web/HTML/Element/ul "The HTML <ul> element represe'
            'nts an unordered list of items, typically rendered as a bulleted list.")'
            ' element should be styled using [CSS](https://developer.mozilla.org/en-U'
            'S/docs/CSS). To give a similar effect as the `compact` attribute, the [C'
            'SS](https://developer.mozilla.org/en-US/docs/CSS) property [line-height]'
            '(https://developer.mozilla.org/en-US/docs/CSS/line-height) can be used w'
            'ith a value of `80%`.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/ul'),
    ],
  ),
  HtmlTagData('li',
    description: HtmlMarkupContent(
      'markdown',
      'The li element represents a list item. If its parent element is an ol, u'
        'l, or menu element, then the element is an item of the parent element\'s'
        ' list, as defined for those elements. Otherwise, the list item has no de'
        'fined list-related relationship to any other li element.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('value',
        description: HtmlMarkupContent(
          'markdown',
          'This integer attribute indicates the current ordinal value of the list i'
            'tem as defined by the [`<ol>`](https://developer.mozilla.org/en-US/docs/'
            'Web/HTML/Element/ol "The HTML <ol> element represents an ordered list of'
            ' items, typically rendered as a numbered list.") element. The only allow'
            'ed value for this attribute is a number, even if the list is displayed w'
            'ith Roman numerals or letters. List items that follow this one continue '
            'numbering from the value set. The **value** attribute has no meaning for'
            ' unordered lists ([`<ul>`](https://developer.mozilla.org/en-US/docs/Web/'
            'HTML/Element/ul "The HTML <ul> element represents an unordered list of i'
            'tems, typically rendered as a bulleted list.")) or for menus ([`<menu>`]'
            '(https://developer.mozilla.org/en-US/docs/Web/HTML/Element/menu "The HTM'
            'L <menu> element represents a group of commands that a user can perform '
            'or activate. This includes both list menus, which might appear across th'
            'e top of a screen, as well as context menus, such as those that might ap'
            'pear underneath a button after it has been clicked.")).\n\n**Note**: Thi'
            's attribute was deprecated in HTML4, but reintroduced in HTML5.\n\n**Not'
            'e:** Prior to Gecko 9.0, negative values were incorrectly converted to 0'
            '. Starting in Gecko 9.0 all integer values are correctly parsed.',
        ),
      ),
      HtmlAttributeData('type',
        description: HtmlMarkupContent(
          'markdown',
          'This character attribute indicates the numbering type:\n\n*   `a`: lower'
            'case letters\n*   `A`: uppercase letters\n*   `i`: lowercase Roman numer'
            'als\n*   `I`: uppercase Roman numerals\n*   `1`: numbers\n\nThis type ov'
            'errides the one used by its parent [`<ol>`](https://developer.mozilla.or'
            'g/en-US/docs/Web/HTML/Element/ol "The HTML <ol> element represents an or'
            'dered list of items, typically rendered as a numbered list.") element, i'
            'f any.\n\n**Usage note:** This attribute has been deprecated: use the CS'
            'S [`list-style-type`](https://developer.mozilla.org/en-US/docs/Web/CSS/l'
            'ist-style-type "The list-style-type CSS property sets the marker (such a'
            's a disc, character, or custom counter style) of a list item element.") '
            'property instead.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/li'),
    ],
  ),
  HtmlTagData('dl',
    description: HtmlMarkupContent(
      'markdown',
      'The dl element represents an association list consisting of zero or more'
        ' name-value groups (a description list). A name-value group consists of '
        'one or more names (dt elements) followed by one or more values (dd eleme'
        'nts), ignoring any nodes other than dt and dd elements. Within a single '
        'dl element, there should not be more than one dt element for each name.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/dl'),
    ],
  ),
  HtmlTagData('dt',
    description: HtmlMarkupContent(
      'markdown',
      'The dt element represents the term, or name, part of a term-description '
        'group in a description list (dl element).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/dt'),
    ],
  ),
  HtmlTagData('dd',
    description: HtmlMarkupContent(
      'markdown',
      'The dd element represents the description, definition, or value, part of'
        ' a term-description group in a description list (dl element).',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('nowrap',
        description: HtmlMarkupContent(
          'markdown',
          'If the value of this attribute is set to `yes`, the definition text will'
            ' not wrap. The default value is `no`.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/dd'),
    ],
  ),
  HtmlTagData('figure',
    description: HtmlMarkupContent(
      'markdown',
      'The figure element represents some flow content, optionally with a capti'
        'on, that is self-contained (like a complete sentence) and is typically r'
        'eferenced as a single unit from the main flow of the document.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/figure'),
    ],
  ),
  HtmlTagData('figcaption',
    description: HtmlMarkupContent(
      'markdown',
      'The figcaption element represents a caption or legend for the rest of th'
        'e contents of the figcaption element\'s parent figure element, if any.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/figcaption'),
    ],
  ),
  HtmlTagData('main',
    description: HtmlMarkupContent(
      'markdown',
      'The main element represents the main content of the body of a document o'
        'r application. The main content area consists of content that is directl'
        'y related to or expands upon the central topic of a document or central '
        'functionality of an application.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/main'),
    ],
  ),
  HtmlTagData('div',
    description: HtmlMarkupContent(
      'markdown',
      'The div element has no special meaning at all. It represents its childre'
        'n. It can be used with the class, lang, and title attributes to mark up '
        'semantics common to a group of consecutive elements.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/div'),
    ],
  ),
  HtmlTagData('a',
    description: HtmlMarkupContent(
      'markdown',
      'If the a element has an href attribute, then it represents a hyperlink ('
        'a hypertext anchor) labeled by its contents.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('href',
        description: HtmlMarkupContent(
          'markdown',
          'Contains a URL or a URL fragment that the hyperlink points to.\nA URL fr'
            'agment is a name preceded by a hash mark (`#`), which specifies an inter'
            'nal target location (an [`id`](https://developer.mozilla.org/en-US/docs/'
            'Web/HTML/Global_attributes#attr-id) of an HTML element) within the curre'
            'nt document. URLs are not restricted to Web (HTTP)-based documents, but '
            'can use any protocol supported by the browser. For example, [`file:`](ht'
            'tps://en.wikipedia.org/wiki/File_URI_scheme), `ftp:`, and `mailto:` work'
            ' in most browsers.\n\n**Note:** You can use `href="#top"` or the empty f'
            'ragment `href="#"` to link to the top of the current page. [This behavio'
            'r is specified by HTML5](https://www.w3.org/TR/html5/single-page.html#sc'
            'roll-to-fragid).',
        ),
      ),
      HtmlAttributeData('target',
        description: HtmlMarkupContent(
          'markdown',
          'Specifies where to display the linked URL. It is a name of, or keyword f'
            'or, a _browsing context_: a tab, window, or `<iframe>`. The following ke'
            'ywords have special meanings:\n\n*   `_self`: Load the URL into the same'
            ' browsing context as the current one. This is the default behavior.\n*  '
            ' `_blank`: Load the URL into a new browsing context. This is usually a t'
            'ab, but users can configure browsers to use new windows instead.\n*   `_'
            'parent`: Load the URL into the parent browsing context of the current on'
            'e. If there is no parent, this behaves the same way as `_self`.\n*   `_t'
            'op`: Load the URL into the top-level browsing context (that is, the "hig'
            'hest" browsing context that is an ancestor of the current one, and has n'
            'o parent). If there is no parent, this behaves the same way as `_self`.'
            '\n\n**Note:** When using `target`, consider adding `rel="noreferrer"` to'
            ' avoid exploitation of the `window.opener` API.\n\n**Note:** Linking to '
            'another page using `target="_blank"` will run the new page on the same p'
            'rocess as your page. If the new page is executing expensive JS, your pag'
            'e\'s performance may suffer. To avoid this use `rel="noopener"`.',
        ),
        valueSet: 'target',
      ),
      HtmlAttributeData('download',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute instructs browsers to download a URL instead of navigatin'
            'g to it, so the user will be prompted to save it as a local file. If the'
            ' attribute has a value, it is used as the pre-filled file name in the Sa'
            've prompt (the user can still change the file name if they want). There '
            'are no restrictions on allowed values, though `/` and `\\` are converted'
            ' to underscores. Most file systems limit some punctuation in file names,'
            ' and browsers will adjust the suggested name accordingly.\n\n**Notes:**'
            '\n\n*   This attribute only works for [same-origin URLs](https://develop'
            'er.mozilla.org/en-US/docs/Web/Security/Same-origin_policy).\n*   Althoug'
            'h HTTP(s) URLs need to be in the same-origin, [`blob:` URLs](https://dev'
            'eloper.mozilla.org/en-US/docs/Web/API/URL.createObjectURL) and [`data:` '
            'URLs](https://developer.mozilla.org/en-US/docs/Web/HTTP/Basics_of_HTTP/D'
            'ata_URIs) are allowed so that content generated by JavaScript, such as p'
            'ictures created in an image-editor Web app, can be downloaded.\n*   If t'
            'he HTTP header [`Content-Disposition:`](https://developer.mozilla.org/en'
            '-US/docs/Web/HTTP/Headers/Content-Disposition) gives a different filenam'
            'e than this attribute, the HTTP header takes priority over this attribut'
            'e.\n*   If `Content-Disposition:` is set to `inline`, Firefox prioritize'
            's `Content-Disposition`, like the filename case, while Chrome prioritize'
            's the `download` attribute.',
        ),
      ),
      HtmlAttributeData('ping',
        description: HtmlMarkupContent(
          'markdown',
          'Contains a space-separated list of URLs to which, when the hyperlink is '
            'followed, [`POST`](https://developer.mozilla.org/en-US/docs/Web/HTTP/Met'
            'hods/POST "The HTTP POST method sends data to the server. The type of th'
            'e body of the request is indicated by the Content-Type header.") request'
            's with the body `PING` will be sent by the browser (in the background). '
            'Typically used for tracking.',
        ),
      ),
      HtmlAttributeData('rel',
        description: HtmlMarkupContent(
          'markdown',
          'Specifies the relationship of the target object to the link object. The '
            'value is a space-separated list of [link types](https://developer.mozill'
            'a.org/en-US/docs/Web/HTML/Link_types).',
        ),
      ),
      HtmlAttributeData('hreflang',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute indicates the human language of the linked resource. It i'
            's purely advisory, with no built-in functionality. Allowed values are de'
            'termined by [BCP47](https://www.ietf.org/rfc/bcp/bcp47.txt "Tags for Ide'
            'ntifying Languages").',
        ),
      ),
      HtmlAttributeData('type',
        description: HtmlMarkupContent(
          'markdown',
          'Specifies the media type in the form of a [MIME type](https://developer.'
            'mozilla.org/en-US/docs/Glossary/MIME_type "MIME type: A MIME type (now p'
            'roperly called "media type", but also sometimes "content type") is a str'
            'ing sent along with a file indicating the type of the file (describing t'
            'he content format, for example, a sound file might be labeled audio/ogg,'
            ' or an image file image/png).") for the linked URL. It is purely advisor'
            'y, with no built-in functionality.',
        ),
      ),
      HtmlAttributeData('referrerpolicy',
        description: HtmlMarkupContent(
          'markdown',
          'Indicates which [referrer](https://developer.mozilla.org/en-US/docs/Web/'
            'HTTP/Headers/Referer) to send when fetching the URL:\n\n*   `\'no-referr'
            'er\'` means the `Referer:` header will not be sent.\n*   `\'no-referrer-'
            'when-downgrade\'` means no `Referer:` header will be sent when navigatin'
            'g to an origin without HTTPS. This is the default behavior.\n*   `\'orig'
            'in\'` means the referrer will be the [origin](https://developer.mozilla.'
            'org/en-US/docs/Glossary/Origin) of the page, not including information a'
            'fter the domain.\n*   `\'origin-when-cross-origin\'` meaning that naviga'
            'tions to other origins will be limited to the scheme, the host and the p'
            'ort, while navigations on the same origin will include the referrer\'s p'
            'ath.\n*   `\'strict-origin-when-cross-origin\'`\n*   `\'unsafe-url\'` me'
            'ans the referrer will include the origin and path, but not the fragment,'
            ' password, or username. This is unsafe because it can leak data from sec'
            'ure URLs to insecure ones.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/a'),
    ],
  ),
  HtmlTagData('em',
    description: HtmlMarkupContent(
      'markdown',
      'The em element represents stress emphasis of its contents.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/em'),
    ],
  ),
  HtmlTagData('strong',
    description: HtmlMarkupContent(
      'markdown',
      'The strong element represents strong importance, seriousness, or urgency'
        ' for its contents.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/strong'),
    ],
  ),
  HtmlTagData('small',
    description: HtmlMarkupContent(
      'markdown',
      'The small element represents side comments such as small print.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/small'),
    ],
  ),
  HtmlTagData('s',
    description: HtmlMarkupContent(
      'markdown',
      'The s element represents contents that are no longer accurate or no long'
        'er relevant.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/s'),
    ],
  ),
  HtmlTagData('cite',
    description: HtmlMarkupContent(
      'markdown',
      'The cite element represents a reference to a creative work. It must incl'
        'ude the title of the work or the name of the author(person, people or or'
        'ganization) or an URL reference, or a reference in abbreviated form as p'
        'er the conventions used for the addition of citation metadata.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/cite'),
    ],
  ),
  HtmlTagData('q',
    description: HtmlMarkupContent(
      'markdown',
      'The q element represents some phrasing content quoted from another sourc'
        'e.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('cite',
        description: HtmlMarkupContent(
          'markdown',
          'The value of this attribute is a URL that designates a source document o'
            'r message for the information quoted. This attribute is intended to poin'
            't to information explaining the context or the reference for the quote.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/q'),
    ],
  ),
  HtmlTagData('dfn',
    description: HtmlMarkupContent(
      'markdown',
      'The dfn element represents the defining instance of a term. The paragrap'
        'h, description list group, or section that is the nearest ancestor of th'
        'e dfn element must also contain the definition(s) for the term given by '
        'the dfn element.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/dfn'),
    ],
  ),
  HtmlTagData('abbr',
    description: HtmlMarkupContent(
      'markdown',
      'The abbr element represents an abbreviation or acronym, optionally with '
        'its expansion. The title attribute may be used to provide an expansion o'
        'f the abbreviation. The attribute, if specified, must contain an expansi'
        'on of the abbreviation, and nothing else.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/abbr'),
    ],
  ),
  HtmlTagData('ruby',
    description: HtmlMarkupContent(
      'markdown',
      'The ruby element allows one or more spans of phrasing content to be mark'
        'ed with ruby annotations. Ruby annotations are short runs of text presen'
        'ted alongside base text, primarily used in East Asian typography as a gu'
        'ide for pronunciation or to include other annotations. In Japanese, this'
        ' form of typography is also known as furigana. Ruby text can appear on e'
        'ither side, and sometimes both sides, of the base text, and it is possib'
        'le to control its position using CSS. A more complete introduction to ru'
        'by can be found in the Use Cases & Exploratory Approaches for Ruby Marku'
        'p document as well as in CSS Ruby Module Level 1. [RUBY-UC] [CSSRUBY]',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/ruby'),
    ],
  ),
  HtmlTagData('rb',
    description: HtmlMarkupContent(
      'markdown',
      'The rb element marks the base text component of a ruby annotation. When '
        'it is the child of a ruby element, it doesn\'t represent anything itself'
        ', but its parent ruby element uses it as part of determining what it rep'
        'resents.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/rb'),
    ],
  ),
  HtmlTagData('rt',
    description: HtmlMarkupContent(
      'markdown',
      'The rt element marks the ruby text component of a ruby annotation. When '
        'it is the child of a ruby element or of an rtc element that is itself th'
        'e child of a ruby element, it doesn\'t represent anything itself, but it'
        's ancestor ruby element uses it as part of determining what it represent'
        's.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/rt'),
    ],
  ),
  HtmlTagData('rp',
    description: HtmlMarkupContent(
      'markdown',
      'The rp element is used to provide fallback text to be shown by user agen'
        'ts that don\'t support ruby annotations. One widespread convention is to'
        ' provide parentheses around the ruby text component of a ruby annotation'
        '.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/rp'),
    ],
  ),
  HtmlTagData('time',
    description: HtmlMarkupContent(
      'markdown',
      'The time element represents its contents, along with a machine-readable '
        'form of those contents in the datetime attribute. The kind of content is'
        ' limited to various kinds of dates, times, time-zone offsets, and durati'
        'ons, as described below.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('datetime',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute indicates the time and/or date of the element and must be'
            ' in one of the formats described below.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/time'),
    ],
  ),
  HtmlTagData('code',
    description: HtmlMarkupContent(
      'markdown',
      'The code element represents a fragment of computer code. This could be a'
        'n XML element name, a file name, a computer program, or any other string'
        ' that a computer would recognize.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/code'),
    ],
  ),
  HtmlTagData('var',
    description: HtmlMarkupContent(
      'markdown',
      'The var element represents a variable. This could be an actual variable '
        'in a mathematical expression or programming context, an identifier repre'
        'senting a constant, a symbol identifying a physical quantity, a function'
        ' parameter, or just be a term used as a placeholder in prose.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/var'),
    ],
  ),
  HtmlTagData('samp',
    description: HtmlMarkupContent(
      'markdown',
      'The samp element represents sample or quoted output from another program'
        ' or computing system.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/samp'),
    ],
  ),
  HtmlTagData('kbd',
    description: HtmlMarkupContent(
      'markdown',
      'The kbd element represents user input (typically keyboard input, althoug'
        'h it may also be used to represent other input, such as voice commands).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/kbd'),
    ],
  ),
  HtmlTagData('sub',
    description: HtmlMarkupContent(
      'markdown',
      'The sub element represents a subscript.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/sub'),
    ],
  ),
  HtmlTagData('sup',
    description: HtmlMarkupContent(
      'markdown',
      'The sup element represents a superscript.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/sup'),
    ],
  ),
  HtmlTagData('i',
    description: HtmlMarkupContent(
      'markdown',
      'The i element represents a span of text in an alternate voice or mood, o'
        'r otherwise offset from the normal prose in a manner indicating a differ'
        'ent quality of text, such as a taxonomic designation, a technical term, '
        'an idiomatic phrase from another language, transliteration, a thought, o'
        'r a ship name in Western texts.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/i'),
    ],
  ),
  HtmlTagData('b',
    description: HtmlMarkupContent(
      'markdown',
      'The b element represents a span of text to which attention is being draw'
        'n for utilitarian purposes without conveying any extra importance and wi'
        'th no implication of an alternate voice or mood, such as key words in a '
        'document abstract, product names in a review, actionable words in intera'
        'ctive text-driven software, or an article lede.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/b'),
    ],
  ),
  HtmlTagData('u',
    description: HtmlMarkupContent(
      'markdown',
      'The u element represents a span of text with an unarticulated, though ex'
        'plicitly rendered, non-textual annotation, such as labeling the text as '
        'being a proper name in Chinese text (a Chinese proper name mark), or lab'
        'eling the text as being misspelt.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/u'),
    ],
  ),
  HtmlTagData('mark',
    description: HtmlMarkupContent(
      'markdown',
      'The mark element represents a run of text in one document marked or high'
        'lighted for reference purposes, due to its relevance in another context.'
        ' When used in a quotation or other block of text referred to from the pr'
        'ose, it indicates a highlight that was not originally present but which '
        'has been added to bring the reader\'s attention to a part of the text th'
        'at might not have been considered important by the original author when '
        'the block was originally written, but which is now under previously unex'
        'pected scrutiny. When used in the main prose of a document, it indicates'
        ' a part of the document that has been highlighted due to its likely rele'
        'vance to the user\'s current activity.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/mark'),
    ],
  ),
  HtmlTagData('bdi',
    description: HtmlMarkupContent(
      'markdown',
      'The bdi element represents a span of text that is to be isolated from it'
        's surroundings for the purposes of bidirectional text formatting. [BIDI]',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/bdi'),
    ],
  ),
  HtmlTagData('bdo',
    description: HtmlMarkupContent(
      'markdown',
      'The bdo element represents explicit text directionality formatting contr'
        'ol for its children. It allows authors to override the Unicode bidirecti'
        'onal algorithm by explicitly specifying a direction override. [BIDI]',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('dir',
        description: HtmlMarkupContent(
          'markdown',
          'The direction in which text should be rendered in this element\'s conten'
            'ts. Possible values are:\n\n*   `ltr`: Indicates that the text should go'
            ' in a left-to-right direction.\n*   `rtl`: Indicates that the text shoul'
            'd go in a right-to-left direction.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/bdo'),
    ],
  ),
  HtmlTagData('span',
    description: HtmlMarkupContent(
      'markdown',
      'The span element doesn\'t mean anything on its own, but can be useful wh'
        'en used together with the global attributes, e.g. class, lang, or dir. I'
        't represents its children.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/span'),
    ],
  ),
  HtmlTagData('br',
    isVoid: true,
    description: HtmlMarkupContent(
      'markdown',
      'The br element represents a line break.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('clear',
        description: HtmlMarkupContent(
          'markdown',
          'Indicates where to begin the next line after the break.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/br'),
    ],
  ),
  HtmlTagData('wbr',
    isVoid: true,
    description: HtmlMarkupContent(
      'markdown',
      'The wbr element represents a line break opportunity.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/wbr'),
    ],
  ),
  HtmlTagData('ins',
    description: HtmlMarkupContent(
      'markdown',
      'The ins element represents an addition to the document.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('cite',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute defines the URI of a resource that explains the change, s'
            'uch as a link to meeting minutes or a ticket in a troubleshooting system'
            '.',
        ),
      ),
      HtmlAttributeData('datetime',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute indicates the time and date of the change and must be a v'
            'alid date with an optional time string. If the value cannot be parsed as'
            ' a date with an optional time string, the element does not have an assoc'
            'iated time stamp. For the format of the string without a time, see [Form'
            'at of a valid date string](https://developer.mozilla.org/en-US/docs/Web/'
            'HTML/Date_and_time_formats#Format_of_a_valid_date_string "Certain HTML e'
            'lements use date and/or time values. The formats of the strings that spe'
            'cify these are described in this article.") in [Date and time formats us'
            'ed in HTML](https://developer.mozilla.org/en-US/docs/Web/HTML/Date_and_t'
            'ime_formats "Certain HTML elements use date and/or time values. The form'
            'ats of the strings that specify these are described in this article."). '
            'The format of the string if it includes both date and time is covered in'
            ' [Format of a valid local date and time string](https://developer.mozill'
            'a.org/en-US/docs/Web/HTML/Date_and_time_formats#Format_of_a_valid_local_'
            'date_and_time_string "Certain HTML elements use date and/or time values.'
            ' The formats of the strings that specify these are described in this art'
            'icle.") in [Date and time formats used in HTML](https://developer.mozill'
            'a.org/en-US/docs/Web/HTML/Date_and_time_formats "Certain HTML elements u'
            'se date and/or time values. The formats of the strings that specify thes'
            'e are described in this article.").',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/ins'),
    ],
  ),
  HtmlTagData('del',
    description: HtmlMarkupContent(
      'markdown',
      'The del element represents a removal from the document.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('cite',
        description: HtmlMarkupContent(
          'markdown',
          'A URI for a resource that explains the change (for example, meeting minu'
            'tes).',
        ),
      ),
      HtmlAttributeData('datetime',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute indicates the time and date of the change and must be a v'
            'alid date string with an optional time. If the value cannot be parsed as'
            ' a date with an optional time string, the element does not have an assoc'
            'iated time stamp. For the format of the string without a time, see [Form'
            'at of a valid date string](https://developer.mozilla.org/en-US/docs/Web/'
            'HTML/Date_and_time_formats#Format_of_a_valid_date_string "Certain HTML e'
            'lements use date and/or time values. The formats of the strings that spe'
            'cify these are described in this article.") in [Date and time formats us'
            'ed in HTML](https://developer.mozilla.org/en-US/docs/Web/HTML/Date_and_t'
            'ime_formats "Certain HTML elements use date and/or time values. The form'
            'ats of the strings that specify these are described in this article."). '
            'The format of the string if it includes both date and time is covered in'
            ' [Format of a valid local date and time string](https://developer.mozill'
            'a.org/en-US/docs/Web/HTML/Date_and_time_formats#Format_of_a_valid_local_'
            'date_and_time_string "Certain HTML elements use date and/or time values.'
            ' The formats of the strings that specify these are described in this art'
            'icle.") in [Date and time formats used in HTML](https://developer.mozill'
            'a.org/en-US/docs/Web/HTML/Date_and_time_formats "Certain HTML elements u'
            'se date and/or time values. The formats of the strings that specify thes'
            'e are described in this article.").',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/del'),
    ],
  ),
  HtmlTagData('picture',
    description: HtmlMarkupContent(
      'markdown',
      'The picture element is a container which provides multiple sources to it'
        's contained img element to allow authors to declaratively control or giv'
        'e hints to the user agent about which image resource to use, based on th'
        'e screen pixel density, viewport size, image format, and other factors. '
        'It represents its children.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/picture'),
    ],
  ),
  HtmlTagData('img',
    isVoid: true,
    description: HtmlMarkupContent(
      'markdown',
      'An img element represents an image.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('alt',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute defines an alternative text description of the image.\n\n'
            '**Note:** Browsers do not always display the image referenced by the ele'
            'ment. This is the case for non-graphical browsers (including those used '
            'by people with visual impairments), if the user chooses not to display i'
            'mages, or if the browser cannot display the image because it is invalid '
            'or an [unsupported type](#Supported_image_formats). In these cases, the '
            'browser may replace the image with the text defined in this element\'s `'
            'alt` attribute. You should, for these reasons and others, provide a usef'
            'ul value for `alt` whenever possible.\n\n**Note:** Omitting this attribu'
            'te altogether indicates that the image is a key part of the content, and'
            ' no textual equivalent is available. Setting this attribute to an empty '
            'string (`alt=""`) indicates that this image is _not_ a key part of the c'
            'ontent (decorative), and that non-visual browsers may omit it from rende'
            'ring.',
        ),
      ),
      HtmlAttributeData('src',
        description: HtmlMarkupContent(
          'markdown',
          'The image URL. This attribute is mandatory for the `<img>` element. On b'
            'rowsers supporting `srcset`, `src` is treated like a candidate image wit'
            'h a pixel density descriptor `1x` unless an image with this pixel densit'
            'y descriptor is already defined in `srcset,` or unless `srcset` contains'
            ' \'`w`\' descriptors.',
        ),
      ),
      HtmlAttributeData('srcset',
        description: HtmlMarkupContent(
          'markdown',
          'A list of one or more strings separated by commas indicating a set of po'
            'ssible image sources for the user agent to use. Each string is composed '
            'of:\n\n1.  a URL to an image,\n2.  optionally, whitespace followed by on'
            'e of:\n    *   A width descriptor, or a positive integer directly follow'
            'ed by \'`w`\'. The width descriptor is divided by the source size given '
            'in the `sizes` attribute to calculate the effective pixel density.\n    '
            '*   A pixel density descriptor, which is a positive floating point numbe'
            'r directly followed by \'`x`\'.\n\nIf no descriptor is specified, the so'
            'urce is assigned the default descriptor: `1x`.\n\nIt is incorrect to mix'
            ' width descriptors and pixel density descriptors in the same `srcset` at'
            'tribute. Duplicate descriptors (for instance, two sources in the same `s'
            'rcset` which are both described with \'`2x`\') are also invalid.\n\nThe '
            'user agent selects any one of the available sources at its discretion. T'
            'his provides them with significant leeway to tailor their selection base'
            'd on things like user preferences or bandwidth conditions. See our [Resp'
            'onsive images](https://developer.mozilla.org/en-US/docs/Learn/HTML/Multi'
            'media_and_embedding/Responsive_images) tutorial for an example.',
        ),
      ),
      HtmlAttributeData('crossorigin',
        description: HtmlMarkupContent(
          'markdown',
          'This enumerated attribute indicates if the fetching of the related image'
            ' must be done using CORS or not. [CORS-enabled images](https://developer'
            '.mozilla.org/en-US/docs/CORS_Enabled_Image) can be reused in the [`<canv'
            'as>`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/canvas "'
            'Use the HTML <canvas> element with either the canvas scripting API or th'
            'e WebGL API to draw graphics and animations.") element without being "[t'
            'ainted](https://developer.mozilla.org/en-US/docs/Web/HTML/CORS_enabled_i'
            'mage#What_is_a_tainted_canvas)." The allowed values are:\n`anonymous`\n'
            '\nA cross-origin request (i.e., with `Origin:` HTTP header) is performed'
            ', but no credential is sent (i.e., no cookie, X.509 certificate, or HTTP'
            ' Basic authentication). If the server does not give credentials to the o'
            'rigin site (by not setting the [`Access-Control-Allow-Origin`](https://d'
            'eveloper.mozilla.org/en-US/docs/Web/HTTP/Headers/Access-Control-Allow-Or'
            'igin "The Access-Control-Allow-Origin response header indicates whether '
            'the response can be shared with requesting code from the given origin.")'
            ' HTTP header), the image will be tainted and its usage restricted.\n\n`u'
            'se-credentials`\n\nA cross-origin request (i.e., with the [`Origin`](htt'
            'ps://developer.mozilla.org/en-US/docs/Web/HTTP/Headers/Origin "The Origi'
            'n request header indicates where a fetch originates from. It doesn\'t in'
            'clude any path information, but only the server name. It is sent with CO'
            'RS requests, as well as with POST requests. It is similar to the Referer'
            ' header, but, unlike this header, it doesn\'t disclose the whole path.")'
            ' HTTP header) performed along with credentials sent (i.e., a cookie, cer'
            'tificate, or HTTP Basic authentication). If the server does not give cre'
            'dentials to the origin site (through the `Access-Control-Allow-Credentia'
            'ls` HTTP header), the image will be tainted and its usage restricted.\n'
            '\nIf the attribute is not present, the resource is fetched without a COR'
            'S request (i.e., without sending the `Origin` HTTP header), preventing i'
            'ts non-tainted usage in [`<canvas>`](https://developer.mozilla.org/en-US'
            '/docs/Web/HTML/Element/canvas "Use the HTML <canvas> element with either'
            ' the canvas scripting API or the WebGL API to draw graphics and animatio'
            'ns.") elements. If invalid, it is handled as if the `anonymous` value wa'
            's used. See [CORS settings attributes](https://developer.mozilla.org/en-'
            'US/docs/HTML/CORS_settings_attributes) for additional information.',
        ),
        valueSet: 'xo',
      ),
      HtmlAttributeData('usemap',
        description: HtmlMarkupContent(
          'markdown',
          'The partial URL (starting with \'#\') of an [image map](https://develope'
            'r.mozilla.org/en-US/docs/HTML/Element/map) associated with the element.'
            '\n\n**Note:** You cannot use this attribute if the `<img>` element is a '
            'descendant of an [`<a>`](https://developer.mozilla.org/en-US/docs/Web/HT'
            'ML/Element/a "The HTML <a> element (or anchor element) creates a hyperli'
            'nk to other web pages, files, locations within the same page, email addr'
            'esses, or any other URL.") or [`<button>`](https://developer.mozilla.org'
            '/en-US/docs/Web/HTML/Element/button "The HTML <button> element represent'
            's a clickable button, which can be used in forms or anywhere in a docume'
            'nt that needs simple, standard button functionality.") element.',
        ),
      ),
      HtmlAttributeData('ismap',
        description: HtmlMarkupContent(
          'markdown',
          'This Boolean attribute indicates that the image is part of a server-side'
            ' map. If so, the precise coordinates of a click are sent to the server.'
            '\n\n**Note:** This attribute is allowed only if the `<img>` element is a'
            ' descendant of an [`<a>`](https://developer.mozilla.org/en-US/docs/Web/H'
            'TML/Element/a "The HTML <a> element (or anchor element) creates a hyperl'
            'ink to other web pages, files, locations within the same page, email add'
            'resses, or any other URL.") element with a valid [`href`](https://develo'
            'per.mozilla.org/en-US/docs/Web/HTML/Element/a#attr-href) attribute.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('width',
        description: HtmlMarkupContent(
          'markdown',
          'The intrinsic width of the image in pixels.',
        ),
      ),
      HtmlAttributeData('height',
        description: HtmlMarkupContent(
          'markdown',
          'The intrinsic height of the image in pixels.',
        ),
      ),
      HtmlAttributeData('decoding',
        description: HtmlMarkupContent(
          'markdown',
          'Provides an image decoding hint to the browser. The allowed values are:'
            '\n`sync`\n\nDecode the image synchronously for atomic presentation with '
            'other content.\n\n`async`\n\nDecode the image asynchronously to reduce d'
            'elay in presenting other content.\n\n`auto`\n\nDefault mode, which indic'
            'ates no preference for the decoding mode. The browser decides what is be'
            'st for the user.',
        ),
        valueSet: 'decoding',
      ),
      HtmlAttributeData('loading',
        description: HtmlMarkupContent(
          'markdown',
          'Indicates how the browser should load the image.',
        ),
        valueSet: 'loading',
      ),
      HtmlAttributeData('referrerpolicy',
        description: HtmlMarkupContent(
          'markdown',
          'A string indicating which referrer to use when fetching the resource:\n'
            '\n*   `no-referrer:` The [`Referer`](https://developer.mozilla.org/en-US'
            '/docs/Web/HTTP/Headers/Referer "The Referer request header contains the '
            'address of the previous web page from which a link to the currently requ'
            'ested page was followed. The Referer header allows servers to identify w'
            'here people are visiting them from and may use that data for analytics, '
            'logging, or optimized caching, for example.") header will not be sent.\n'
            '*   `no-referrer-when-downgrade:` No `Referer` header will be sent when '
            'navigating to an origin without TLS (HTTPS). This is a user agent’s defa'
            'ult behavior if no policy is otherwise specified.\n*   `origin:` The `Re'
            'ferer` header will include the page of origin\'s scheme, the host, and t'
            'he port.\n*   `origin-when-cross-origin:` Navigating to other origins wi'
            'll limit the included referral data to the scheme, the host and the port'
            ', while navigating from the same origin will include the referrer\'s ful'
            'l path.\n*   `unsafe-url:` The `Referer` header will include the origin '
            'and the path, but not the fragment, password, or username. This case is '
            'unsafe because it can leak origins and paths from TLS-protected resource'
            's to insecure origins.',
        ),
        valueSet: 'referrerpolicy',
      ),
      HtmlAttributeData('sizes',
        description: HtmlMarkupContent(
          'markdown',
          'A list of one or more strings separated by commas indicating a set of so'
            'urce sizes. Each source size consists of:\n\n1.  a media condition. This'
            ' must be omitted for the last item.\n2.  a source size value.\n\nSource '
            'size values specify the intended display size of the image. User agents '
            'use the current source size to select one of the sources supplied by the'
            ' `srcset` attribute, when those sources are described using width (\'`w`'
            '\') descriptors. The selected source size affects the intrinsic size of '
            'the image (the image’s display size if no CSS styling is applied). If th'
            'e `srcset` attribute is absent, or contains no values with a width (`w`)'
            ' descriptor, then the `sizes` attribute has no effect.',
        ),
      ),
      HtmlAttributeData('importance',
        description: HtmlMarkupContent(
          'markdown',
          'Indicates the relative importance of the resource. Priority hints are de'
            'legated using the values:',
        ),
      ),
      HtmlAttributeData('importance',
        description: HtmlMarkupContent(
          'markdown',
          '`auto`: Indicates **no preference**. The browser may use its own heurist'
            'ics to decide the priority of the image.\n\n`high`: Indicates to the bro'
            'wser that the image is of **high** priority.\n\n`low`: Indicates to the '
            'browser that the image is of **low** priority.',
        ),
      ),
      HtmlAttributeData('intrinsicsize',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute tells the browser to ignore the actual intrinsic size of '
            'the image and pretend it’s the size specified in the attribute. Specific'
            'ally, the image would raster at these dimensions and `naturalWidth`/`nat'
            'uralHeight` on images would return the values specified in this attribut'
            'e. [Explainer](https://github.com/ojanvafai/intrinsicsize-attribute), [e'
            'xamples](https://googlechrome.github.io/samples/intrinsic-size/index.htm'
            'l)',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/img'),
    ],
  ),
  HtmlTagData('iframe',
    description: HtmlMarkupContent(
      'markdown',
      'The iframe element represents a nested browsing context.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('src',
        description: HtmlMarkupContent(
          'markdown',
          'The URL of the page to embed. Use a value of `about:blank` to embed an e'
            'mpty page that conforms to the [same-origin policy](https://developer.mo'
            'zilla.org/en-US/docs/Web/Security/Same-origin_policy#Inherited_origins).'
            ' Also note that programatically removing an `<iframe>`\'s src attribute '
            '(e.g. via [`Element.removeAttribute()`](https://developer.mozilla.org/en'
            '-US/docs/Web/API/Element/removeAttribute "The Element method removeAttri'
            'bute() removes the attribute with the specified name from the element.")'
            ') causes `about:blank` to be loaded in the frame in Firefox (from versio'
            'n 65), Chromium-based browsers, and Safari/iOS.',
        ),
      ),
      HtmlAttributeData('srcdoc',
        description: HtmlMarkupContent(
          'markdown',
          'Inline HTML to embed, overriding the `src` attribute. If a browser does '
            'not support the `srcdoc` attribute, it will fall back to the URL in the '
            '`src` attribute.',
        ),
      ),
      HtmlAttributeData('name',
        description: HtmlMarkupContent(
          'markdown',
          'A targetable name for the embedded browsing context. This can be used in'
            ' the `target` attribute of the [`<a>`](https://developer.mozilla.org/en-'
            'US/docs/Web/HTML/Element/a "The HTML <a> element (or anchor element) cre'
            'ates a hyperlink to other web pages, files, locations within the same pa'
            'ge, email addresses, or any other URL."), [`<form>`](https://developer.m'
            'ozilla.org/en-US/docs/Web/HTML/Element/form "The HTML <form> element rep'
            'resents a document section that contains interactive controls for submit'
            'ting information to a web server."), or [`<base>`](https://developer.moz'
            'illa.org/en-US/docs/Web/HTML/Element/base "The HTML <base> element speci'
            'fies the base URL to use for all relative URLs contained within a docume'
            'nt. There can be only one <base> element in a document.") elements; the '
            '`formtarget` attribute of the [`<input>`](https://developer.mozilla.org/'
            'en-US/docs/Web/HTML/Element/input "The HTML <input> element is used to c'
            'reate interactive controls for web-based forms in order to accept data f'
            'rom the user; a wide variety of types of input data and control widgets '
            'are available, depending on the device and user agent.") or [`<button>`]'
            '(https://developer.mozilla.org/en-US/docs/Web/HTML/Element/button "The H'
            'TML <button> element represents a clickable button, which can be used in'
            ' forms or anywhere in a document that needs simple, standard button func'
            'tionality.") elements; or the `windowName` parameter in the [`window.ope'
            'n()`](https://developer.mozilla.org/en-US/docs/Web/API/Window/open "The '
            'Window interface\'s open() method loads the specified resource into the '
            'browsing context (window, <iframe> or tab) with the specified name. If t'
            'he name doesn\'t exist, then a new window is opened and the specified re'
            'source is loaded into its browsing context.") method.',
        ),
      ),
      HtmlAttributeData('sandbox',
        description: HtmlMarkupContent(
          'markdown',
          'Applies extra restrictions to the content in the frame. The value of the'
            ' attribute can either be empty to apply all restrictions, or space-separ'
            'ated tokens to lift particular restrictions:\n\n*   `allow-forms`: Allow'
            's the resource to submit forms. If this keyword is not used, form submis'
            'sion is blocked.\n*   `allow-modals`: Lets the resource [open modal wind'
            'ows](https://html.spec.whatwg.org/multipage/origin.html#sandboxed-modals'
            '-flag).\n*   `allow-orientation-lock`: Lets the resource [lock the scree'
            'n orientation](https://developer.mozilla.org/en-US/docs/Web/API/Screen/l'
            'ockOrientation).\n*   `allow-pointer-lock`: Lets the resource use the [P'
            'ointer Lock API](https://developer.mozilla.org/en-US/docs/WebAPI/Pointer'
            '_Lock).\n*   `allow-popups`: Allows popups (such as `window.open()`, `ta'
            'rget="_blank"`, or `showModalDialog()`). If this keyword is not used, th'
            'e popup will silently fail to open.\n*   `allow-popups-to-escape-sandbox'
            '`: Lets the sandboxed document open new windows without those windows in'
            'heriting the sandboxing. For example, this can safely sandbox an adverti'
            'sement without forcing the same restrictions upon the page the ad links '
            'to.\n*   `allow-presentation`: Lets the resource start a [presentation s'
            'ession](https://developer.mozilla.org/en-US/docs/Web/API/PresentationReq'
            'uest).\n*   `allow-same-origin`: If this token is not used, the resource'
            ' is treated as being from a special origin that always fails the [same-o'
            'rigin policy](https://developer.mozilla.org/en-US/docs/Glossary/same-ori'
            'gin_policy "same-origin policy: The same-origin policy is a critical sec'
            'urity mechanism that restricts how a document or script loaded from one '
            'origin can interact with a resource from another origin.").\n*   `allow-'
            'scripts`: Lets the resource run scripts (but not create popup windows).'
            '\n*   `allow-storage-access-by-user-activation` : Lets the resource requ'
            'est access to the parent\'s storage capabilities with the [Storage Acces'
            's API](https://developer.mozilla.org/en-US/docs/Web/API/Storage_Access_A'
            'PI).\n*   `allow-top-navigation`: Lets the resource navigate the top-lev'
            'el browsing context (the one named `_top`).\n*   `allow-top-navigation-b'
            'y-user-activation`: Lets the resource navigate the top-level browsing co'
            'ntext, but only if initiated by a user gesture.\n\n**Notes about sandbox'
            'ing:**\n\n*   When the embedded document has the same origin as the embe'
            'dding page, it is **strongly discouraged** to use both `allow-scripts` a'
            'nd `allow-same-origin`, as that lets the embedded document remove the `s'
            'andbox` attribute — making it no more secure than not using the `sandbox'
            '` attribute at all.\n*   Sandboxing is useless if the attacker can displ'
            'ay content outside a sandboxed `iframe` — such as if the viewer opens th'
            'e frame in a new tab. Such content should be also served from a _separat'
            'e origin_ to limit potential damage.\n*   The `sandbox` attribute is uns'
            'upported in Internet Explorer 9 and earlier.',
        ),
        valueSet: 'sb',
      ),
      HtmlAttributeData('seamless',
        valueSet: 'v',
      ),
      HtmlAttributeData('allowfullscreen',
        description: HtmlMarkupContent(
          'markdown',
          'Set to `true` if the `<iframe>` can activate fullscreen mode by calling '
            'the [`requestFullscreen()`](https://developer.mozilla.org/en-US/docs/Web'
            '/API/Element/requestFullscreen "The Element.requestFullscreen() method i'
            'ssues an asynchronous request to make the element be displayed in full-s'
            'creen mode.") method.\nThis attribute is considered a legacy attribute a'
            'nd redefined as `allow="fullscreen"`.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('width',
        description: HtmlMarkupContent(
          'markdown',
          'The width of the frame in CSS pixels. Default is `300`.',
        ),
      ),
      HtmlAttributeData('height',
        description: HtmlMarkupContent(
          'markdown',
          'The height of the frame in CSS pixels. Default is `150`.',
        ),
      ),
      HtmlAttributeData('allow',
        description: HtmlMarkupContent(
          'markdown',
          'Specifies a [feature policy](https://developer.mozilla.org/en-US/docs/We'
            'b/HTTP/Feature_Policy) for the `<iframe>`.',
        ),
      ),
      HtmlAttributeData('allowpaymentrequest',
        description: HtmlMarkupContent(
          'markdown',
          'Set to `true` if a cross-origin `<iframe>` should be allowed to invoke t'
            'he [Payment Request API](https://developer.mozilla.org/en-US/docs/Web/AP'
            'I/Payment_Request_API).',
        ),
      ),
      HtmlAttributeData('allowpaymentrequest',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute is considered a legacy attribute and redefined as `allow='
            '"payment"`.',
        ),
      ),
      HtmlAttributeData('csp',
        description: HtmlMarkupContent(
          'markdown',
          'A [Content Security Policy](https://developer.mozilla.org/en-US/docs/Web'
            '/HTTP/CSP) enforced for the embedded resource. See [`HTMLIFrameElement.c'
            'sp`](https://developer.mozilla.org/en-US/docs/Web/API/HTMLIFrameElement/'
            'csp "The csp property of the HTMLIFrameElement interface specifies the C'
            'ontent Security Policy that an embedded document must agree to enforce u'
            'pon itself.") for details.',
        ),
      ),
      HtmlAttributeData('importance',
        description: HtmlMarkupContent(
          'markdown',
          'The download priority of the resource in the `<iframe>`\'s `src` attribu'
            'te. Allowed values:\n\n`auto` (default)\n\nNo preference. The browser us'
            'es its own heuristics to decide the priority of the resource.\n\n`high`'
            '\n\nThe resource should be downloaded before other lower-priority page r'
            'esources.\n\n`low`\n\nThe resource should be downloaded after other high'
            'er-priority page resources.',
        ),
      ),
      HtmlAttributeData('referrerpolicy',
        description: HtmlMarkupContent(
          'markdown',
          'Indicates which [referrer](https://developer.mozilla.org/en-US/docs/Web/'
            'API/Document/referrer) to send when fetching the frame\'s resource:\n\n*'
            '   `no-referrer`: The [`Referer`](https://developer.mozilla.org/en-US/do'
            'cs/Web/HTTP/Headers/Referer "The Referer request header contains the add'
            'ress of the previous web page from which a link to the currently request'
            'ed page was followed. The Referer header allows servers to identify wher'
            'e people are visiting them from and may use that data for analytics, log'
            'ging, or optimized caching, for example.") header will not be sent.\n*  '
            ' `no-referrer-when-downgrade` (default): The [`Referer`](https://develop'
            'er.mozilla.org/en-US/docs/Web/HTTP/Headers/Referer "The Referer request '
            'header contains the address of the previous web page from which a link t'
            'o the currently requested page was followed. The Referer header allows s'
            'ervers to identify where people are visiting them from and may use that '
            'data for analytics, logging, or optimized caching, for example.") header'
            ' will not be sent to [origin](https://developer.mozilla.org/en-US/docs/G'
            'lossary/origin "origin: Web content\'s origin is defined by the scheme ('
            'protocol), host (domain), and port of the URL used to access it. Two obj'
            'ects have the same origin only when the scheme, host, and port all match'
            '.")s without [TLS](https://developer.mozilla.org/en-US/docs/Glossary/TLS'
            ' "TLS: Transport Layer Security (TLS), previously known as Secure Socket'
            's Layer (SSL), is a protocol used by applications to communicate securel'
            'y across a network, preventing tampering with and eavesdropping on email'
            ', web browsing, messaging, and other protocols.") ([HTTPS](https://devel'
            'oper.mozilla.org/en-US/docs/Glossary/HTTPS "HTTPS: HTTPS (HTTP Secure) i'
            's an encrypted version of the HTTP protocol. It usually uses SSL or TLS '
            'to encrypt all communication between a client and a server. This secure '
            'connection allows clients to safely exchange sensitive data with a serve'
            'r, for example for banking activities or online shopping.")).\n*   `orig'
            'in`: The sent referrer will be limited to the origin of the referring pa'
            'ge: its [scheme](https://developer.mozilla.org/en-US/docs/Archive/Mozill'
            'a/URIScheme), [host](https://developer.mozilla.org/en-US/docs/Glossary/h'
            'ost "host: A host is a device connected to the Internet (or a local netw'
            'ork). Some hosts called servers offer additional services like serving w'
            'ebpages or storing files and emails."), and [port](https://developer.moz'
            'illa.org/en-US/docs/Glossary/port "port: For a computer connected to a n'
            'etwork with an IP address, a port is a communication endpoint. Ports are'
            ' designated by numbers, and below 1024 each port is associated by defaul'
            't with a specific protocol.").\n*   `origin-when-cross-origin`: The refe'
            'rrer sent to other origins will be limited to the scheme, the host, and '
            'the port. Navigations on the same origin will still include the path.\n*'
            '   `same-origin`: A referrer will be sent for [same origin](https://deve'
            'loper.mozilla.org/en-US/docs/Glossary/Same-origin_policy "same origin: T'
            'he same-origin policy is a critical security mechanism that restricts ho'
            'w a document or script loaded from one origin can interact with a resour'
            'ce from another origin."), but cross-origin requests will contain no ref'
            'errer information.\n*   `strict-origin`: Only send the origin of the doc'
            'ument as the referrer when the protocol security level stays the same (H'
            'TTPS→HTTPS), but don\'t send it to a less secure destination (HTTPS→HTTP'
            ').\n*   `strict-origin-when-cross-origin`: Send a full URL when performi'
            'ng a same-origin request, only send the origin when the protocol securit'
            'y level stays the same (HTTPS→HTTPS), and send no header to a less secur'
            'e destination (HTTPS→HTTP).\n*   `unsafe-url`: The referrer will include'
            ' the origin _and_ the path (but not the [fragment](https://developer.moz'
            'illa.org/en-US/docs/Web/API/HTMLHyperlinkElementUtils/hash), [password]('
            'https://developer.mozilla.org/en-US/docs/Web/API/HTMLHyperlinkElementUti'
            'ls/password), or [username](https://developer.mozilla.org/en-US/docs/Web'
            '/API/HTMLHyperlinkElementUtils/username)). **This value is unsafe**, bec'
            'ause it leaks origins and paths from TLS-protected resources to insecure'
            ' origins.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/iframe'),
    ],
  ),
  HtmlTagData('embed',
    isVoid: true,
    description: HtmlMarkupContent(
      'markdown',
      'The embed element provides an integration point for an external (typical'
        'ly non-HTML) application or interactive content.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('src',
        description: HtmlMarkupContent(
          'markdown',
          'The URL of the resource being embedded.',
        ),
      ),
      HtmlAttributeData('type',
        description: HtmlMarkupContent(
          'markdown',
          'The MIME type to use to select the plug-in to instantiate.',
        ),
      ),
      HtmlAttributeData('width',
        description: HtmlMarkupContent(
          'markdown',
          'The displayed width of the resource, in [CSS pixels](https://drafts.cssw'
            'g.org/css-values/#px). This must be an absolute value; percentages are _'
            'not_ allowed.',
        ),
      ),
      HtmlAttributeData('height',
        description: HtmlMarkupContent(
          'markdown',
          'The displayed height of the resource, in [CSS pixels](https://drafts.css'
            'wg.org/css-values/#px). This must be an absolute value; percentages are '
            '_not_ allowed.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/embed'),
    ],
  ),
  HtmlTagData('object',
    description: HtmlMarkupContent(
      'markdown',
      'The object element can represent an external resource, which, depending '
        'on the type of the resource, will either be treated as an image, as a ne'
        'sted browsing context, or as an external resource to be processed by a p'
        'lugin.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('data',
        description: HtmlMarkupContent(
          'markdown',
          'The address of the resource as a valid URL. At least one of **data** and'
            ' **type** must be defined.',
        ),
      ),
      HtmlAttributeData('type',
        description: HtmlMarkupContent(
          'markdown',
          'The [content type](https://developer.mozilla.org/en-US/docs/Glossary/Con'
            'tent_type) of the resource specified by **data**. At least one of **data'
            '** and **type** must be defined.',
        ),
      ),
      HtmlAttributeData('typemustmatch',
        description: HtmlMarkupContent(
          'markdown',
          'This Boolean attribute indicates if the **type** attribute and the actua'
            'l [content type](https://developer.mozilla.org/en-US/docs/Glossary/Conte'
            'nt_type) of the resource must match to be used.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('name',
        description: HtmlMarkupContent(
          'markdown',
          'The name of valid browsing context (HTML5), or the name of the control ('
            'HTML 4).',
        ),
      ),
      HtmlAttributeData('usemap',
        description: HtmlMarkupContent(
          'markdown',
          'A hash-name reference to a [`<map>`](https://developer.mozilla.org/en-US'
            '/docs/Web/HTML/Element/map "The HTML <map> element is used with <area> e'
            'lements to define an image map (a clickable link area).") element; that '
            'is a \'#\' followed by the value of a [`name`](https://developer.mozilla'
            '.org/en-US/docs/Web/HTML/Element/map#attr-name) of a map element.',
        ),
      ),
      HtmlAttributeData('form',
        description: HtmlMarkupContent(
          'markdown',
          'The form element, if any, that the object element is associated with (it'
            's _form owner_). The value of the attribute must be an ID of a [`<form>`'
            '](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/form "The HT'
            'ML <form> element represents a document section that contains interactiv'
            'e controls for submitting information to a web server.") element in the '
            'same document.',
        ),
      ),
      HtmlAttributeData('width',
        description: HtmlMarkupContent(
          'markdown',
          'The width of the display resource, in [CSS pixels](https://drafts.csswg.'
            'org/css-values/#px). -- (Absolute values only. [NO percentages](https://'
            'html.spec.whatwg.org/multipage/embedded-content.html#dimension-attribute'
            's))',
        ),
      ),
      HtmlAttributeData('height',
        description: HtmlMarkupContent(
          'markdown',
          'The height of the displayed resource, in [CSS pixels](https://drafts.css'
            'wg.org/css-values/#px). -- (Absolute values only. [NO percentages](https'
            '://html.spec.whatwg.org/multipage/embedded-content.html#dimension-attrib'
            'utes))',
        ),
      ),
      HtmlAttributeData('archive',
        description: HtmlMarkupContent(
          'markdown',
          'A space-separated list of URIs for archives of resources for the object.',
        ),
      ),
      HtmlAttributeData('border',
        description: HtmlMarkupContent(
          'markdown',
          'The width of a border around the control, in pixels.',
        ),
      ),
      HtmlAttributeData('classid',
        description: HtmlMarkupContent(
          'markdown',
          'The URI of the object\'s implementation. It can be used together with, o'
            'r in place of, the **data** attribute.',
        ),
      ),
      HtmlAttributeData('codebase',
        description: HtmlMarkupContent(
          'markdown',
          'The base path used to resolve relative URIs specified by **classid**, **'
            'data**, or **archive**. If not specified, the default is the base URI of'
            ' the current document.',
        ),
      ),
      HtmlAttributeData('codetype',
        description: HtmlMarkupContent(
          'markdown',
          'The content type of the data specified by **classid**.',
        ),
      ),
      HtmlAttributeData('declare',
        description: HtmlMarkupContent(
          'markdown',
          'The presence of this Boolean attribute makes this element a declaration '
            'only. The object must be instantiated by a subsequent `<object>` element'
            '. In HTML5, repeat the <object> element completely each that that the re'
            'source is reused.',
        ),
      ),
      HtmlAttributeData('standby',
        description: HtmlMarkupContent(
          'markdown',
          'A message that the browser can show while loading the object\'s implemen'
            'tation and data.',
        ),
      ),
      HtmlAttributeData('tabindex',
        description: HtmlMarkupContent(
          'markdown',
          'The position of the element in the tabbing navigation order for the curr'
            'ent document.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/object'),
    ],
  ),
  HtmlTagData('param',
    isVoid: true,
    description: HtmlMarkupContent(
      'markdown',
      'The param element defines parameters for plugins invoked by object eleme'
        'nts. It does not represent anything on its own.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('name',
        description: HtmlMarkupContent(
          'markdown',
          'Name of the parameter.',
        ),
      ),
      HtmlAttributeData('value',
        description: HtmlMarkupContent(
          'markdown',
          'Specifies the value of the parameter.',
        ),
      ),
      HtmlAttributeData('type',
        description: HtmlMarkupContent(
          'markdown',
          'Only used if the `valuetype` is set to "ref". Specifies the MIME type of'
            ' values found at the URI specified by value.',
        ),
      ),
      HtmlAttributeData('valuetype',
        description: HtmlMarkupContent(
          'markdown',
          'Specifies the type of the `value` attribute. Possible values are:\n\n*  '
            ' data: Default value. The value is passed to the object\'s implementatio'
            'n as a string.\n*   ref: The value is a URI to a resource where run-time'
            ' values are stored.\n*   object: An ID of another [`<object>`](https://d'
            'eveloper.mozilla.org/en-US/docs/Web/HTML/Element/object "The HTML <objec'
            't> element represents an external resource, which can be treated as an i'
            'mage, a nested browsing context, or a resource to be handled by a plugin'
            '.") in the same document.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/param'),
    ],
  ),
  HtmlTagData('video',
    description: HtmlMarkupContent(
      'markdown',
      'A video element is used for playing videos or movies, and audio files wi'
        'th captions.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('src'),
      HtmlAttributeData('crossorigin',
        valueSet: 'xo',
      ),
      HtmlAttributeData('poster'),
      HtmlAttributeData('preload',
        valueSet: 'pl',
      ),
      HtmlAttributeData('autoplay',
        description: HtmlMarkupContent(
          'markdown',
          'A Boolean attribute; if specified, the video automatically begins to pla'
            'y back as soon as it can do so without stopping to finish loading the da'
            'ta.\n**Note**: Sites that automatically play audio (or video with an aud'
            'io track) can be an unpleasant experience for users, so it should be avo'
            'ided when possible. If you must offer autoplay functionality, you should'
            ' make it opt-in (requiring a user to specifically enable it). However, t'
            'his can be useful when creating media elements whose source will be set '
            'at a later time, under user control.\n\nTo disable video autoplay, `auto'
            'play="false"` will not work; the video will autoplay if the attribute is'
            ' there in the `<video>` tag at all. To remove autoplay the attribute nee'
            'ds to be removed altogether.\n\nIn some browsers (e.g. Chrome 70.0) auto'
            'play is not working if no `muted` attribute is present.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('mediagroup'),
      HtmlAttributeData('loop',
        valueSet: 'v',
      ),
      HtmlAttributeData('muted',
        valueSet: 'v',
      ),
      HtmlAttributeData('controls',
        valueSet: 'v',
      ),
      HtmlAttributeData('width'),
      HtmlAttributeData('height'),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/video'),
    ],
  ),
  HtmlTagData('audio',
    description: HtmlMarkupContent(
      'markdown',
      'An audio element represents a sound or audio stream.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('src',
        description: HtmlMarkupContent(
          'markdown',
          'The URL of the audio to embed. This is subject to [HTTP access controls]'
            '(https://developer.mozilla.org/en-US/docs/HTTP_access_control). This is '
            'optional; you may instead use the [`<source>`](https://developer.mozilla'
            '.org/en-US/docs/Web/HTML/Element/source "The HTML <source> element speci'
            'fies multiple media resources for the <picture>, the <audio> element, or'
            ' the <video> element.") element within the audio block to specify the au'
            'dio to embed.',
        ),
      ),
      HtmlAttributeData('crossorigin',
        description: HtmlMarkupContent(
          'markdown',
          'This enumerated attribute indicates whether to use CORS to fetch the rel'
            'ated image. [CORS-enabled resources](https://developer.mozilla.org/en-US'
            '/docs/CORS_Enabled_Image) can be reused in the [`<canvas>`](https://deve'
            'loper.mozilla.org/en-US/docs/Web/HTML/Element/canvas "Use the HTML <canv'
            'as> element with either the canvas scripting API or the WebGL API to dra'
            'w graphics and animations.") element without being _tainted_. The allowe'
            'd values are:\n\nanonymous\n\nSends a cross-origin request without a cre'
            'dential. In other words, it sends the `Origin:` HTTP header without a co'
            'okie, X.509 certificate, or performing HTTP Basic authentication. If the'
            ' server does not give credentials to the origin site (by not setting the'
            ' `Access-Control-Allow-Origin:` HTTP header), the image will be _tainted'
            '_, and its usage restricted.\n\nuse-credentials\n\nSends a cross-origin '
            'request with a credential. In other words, it sends the `Origin:` HTTP h'
            'eader with a cookie, a certificate, or performing HTTP Basic authenticat'
            'ion. If the server does not give credentials to the origin site (through'
            ' `Access-Control-Allow-Credentials:` HTTP header), the image will be _ta'
            'inted_ and its usage restricted.\n\nWhen not present, the resource is fe'
            'tched without a CORS request (i.e. without sending the `Origin:` HTTP he'
            'ader), preventing its non-tainted used in [`<canvas>`](https://developer'
            '.mozilla.org/en-US/docs/Web/HTML/Element/canvas "Use the HTML <canvas> e'
            'lement with either the canvas scripting API or the WebGL API to draw gra'
            'phics and animations.") elements. If invalid, it is handled as if the en'
            'umerated keyword **anonymous** was used. See [CORS settings attributes]('
            'https://developer.mozilla.org/en-US/docs/HTML/CORS_settings_attributes) '
            'for additional information.',
        ),
        valueSet: 'xo',
      ),
      HtmlAttributeData('preload',
        description: HtmlMarkupContent(
          'markdown',
          'This enumerated attribute is intended to provide a hint to the browser a'
            'bout what the author thinks will lead to the best user experience. It ma'
            'y have one of the following values:\n\n*   `none`: Indicates that the au'
            'dio should not be preloaded.\n*   `metadata`: Indicates that only audio '
            'metadata (e.g. length) is fetched.\n*   `auto`: Indicates that the whole'
            ' audio file can be downloaded, even if the user is not expected to use i'
            't.\n*   _empty string_: A synonym of the `auto` value.\n\nIf not set, `p'
            'reload`\'s default value is browser-defined (i.e. each browser may have '
            'its own default value). The spec advises it to be set to `metadata`.\n\n'
            '**Usage notes:**\n\n*   The `autoplay` attribute has precedence over `pr'
            'eload`. If `autoplay` is specified, the browser would obviously need to '
            'start downloading the audio for playback.\n*   The browser is not forced'
            ' by the specification to follow the value of this attribute; it is a mer'
            'e hint.',
        ),
        valueSet: 'pl',
      ),
      HtmlAttributeData('autoplay',
        description: HtmlMarkupContent(
          'markdown',
          'A Boolean attribute: if specified, the audio will automatically begin pl'
            'ayback as soon as it can do so, without waiting for the entire audio fil'
            'e to finish downloading.\n\n**Note**: Sites that automatically play audi'
            'o (or videos with an audio track) can be an unpleasant experience for us'
            'ers, so should be avoided when possible. If you must offer autoplay func'
            'tionality, you should make it opt-in (requiring a user to specifically e'
            'nable it). However, this can be useful when creating media elements whos'
            'e source will be set at a later time, under user control.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('mediagroup'),
      HtmlAttributeData('loop',
        description: HtmlMarkupContent(
          'markdown',
          'A Boolean attribute: if specified, the audio player will automatically s'
            'eek back to the start upon reaching the end of the audio.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('muted',
        description: HtmlMarkupContent(
          'markdown',
          'A Boolean attribute that indicates whether the audio will be initially s'
            'ilenced. Its default value is `false`.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('controls',
        description: HtmlMarkupContent(
          'markdown',
          'If this attribute is present, the browser will offer controls to allow t'
            'he user to control audio playback, including volume, seeking, and pause/'
            'resume playback.',
        ),
        valueSet: 'v',
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/audio'),
    ],
  ),
  HtmlTagData('source',
    isVoid: true,
    description: HtmlMarkupContent(
      'markdown',
      'The source element allows authors to specify multiple alternative media '
        'resources for media elements. It does not represent anything on its own.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('src',
        description: HtmlMarkupContent(
          'markdown',
          'Required for [`<audio>`](https://developer.mozilla.org/en-US/docs/Web/HT'
            'ML/Element/audio "The HTML <audio> element is used to embed sound conten'
            't in documents. It may contain one or more audio sources, represented us'
            'ing the src attribute or the <source> element: the browser will choose t'
            'he most suitable one. It can also be the destination for streamed media,'
            ' using a MediaStream.") and [`<video>`](https://developer.mozilla.org/en'
            '-US/docs/Web/HTML/Element/video "The HTML Video element (<video>) embeds'
            ' a media player which supports video playback into the document."), addr'
            'ess of the media resource. The value of this attribute is ignored when t'
            'he `<source>` element is placed inside a [`<picture>`](https://developer'
            '.mozilla.org/en-US/docs/Web/HTML/Element/picture "The HTML <picture> ele'
            'ment contains zero or more <source> elements and one <img> element to pr'
            'ovide versions of an image for different display/device scenarios.") ele'
            'ment.',
        ),
      ),
      HtmlAttributeData('type',
        description: HtmlMarkupContent(
          'markdown',
          'The MIME-type of the resource, optionally with a `codecs` parameter. See'
            ' [RFC 4281](https://tools.ietf.org/html/rfc4281) for information about h'
            'ow to specify codecs.',
        ),
      ),
      HtmlAttributeData('sizes',
        description: HtmlMarkupContent(
          'markdown',
          'Is a list of source sizes that describes the final rendered width of the'
            ' image represented by the source. Each source size consists of a comma-s'
            'eparated list of media condition-length pairs. This information is used '
            'by the browser to determine, before laying the page out, which image def'
            'ined in [`srcset`](https://developer.mozilla.org/en-US/docs/Web/HTML/Ele'
            'ment/source#attr-srcset) to use.  \nThe `sizes` attribute has an effect '
            'only when the [`<source>`](https://developer.mozilla.org/en-US/docs/Web/'
            'HTML/Element/source "The HTML <source> element specifies multiple media '
            'resources for the <picture>, the <audio> element, or the <video> element'
            '.") element is the direct child of a [`<picture>`](https://developer.moz'
            'illa.org/en-US/docs/Web/HTML/Element/picture "The HTML <picture> element'
            ' contains zero or more <source> elements and one <img> element to provid'
            'e versions of an image for different display/device scenarios.") element'
            '.',
        ),
      ),
      HtmlAttributeData('srcset',
        description: HtmlMarkupContent(
          'markdown',
          'A list of one or more strings separated by commas indicating a set of po'
            'ssible images represented by the source for the browser to use. Each str'
            'ing is composed of:\n\n1.  one URL to an image,\n2.  a width descriptor,'
            ' that is a positive integer directly followed by `\'w\'`. The default va'
            'lue, if missing, is the infinity.\n3.  a pixel density descriptor, that '
            'is a positive floating number directly followed by `\'x\'`. The default '
            'value, if missing, is `1x`.\n\nEach string in the list must have at leas'
            't a width descriptor or a pixel density descriptor to be valid. Among th'
            'e list, there must be only one string containing the same tuple of width'
            ' descriptor and pixel density descriptor.  \nThe browser chooses the mos'
            't adequate image to display at a given point of time.  \nThe `srcset` at'
            'tribute has an effect only when the [`<source>`](https://developer.mozil'
            'la.org/en-US/docs/Web/HTML/Element/source "The HTML <source> element spe'
            'cifies multiple media resources for the <picture>, the <audio> element, '
            'or the <video> element.") element is the direct child of a [`<picture>`]'
            '(https://developer.mozilla.org/en-US/docs/Web/HTML/Element/picture "The '
            'HTML <picture> element contains zero or more <source> elements and one <'
            'img> element to provide versions of an image for different display/devic'
            'e scenarios.") element.',
        ),
      ),
      HtmlAttributeData('media',
        description: HtmlMarkupContent(
          'markdown',
          '[Media query](https://developer.mozilla.org/en-US/docs/CSS/Media_queries'
            ') of the resource\'s intended media; this should be used only in a [`<pi'
            'cture>`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/pictu'
            're "The HTML <picture> element contains zero or more <source> elements a'
            'nd one <img> element to provide versions of an image for different displ'
            'ay/device scenarios.") element.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/source'),
    ],
  ),
  HtmlTagData('track',
    isVoid: true,
    description: HtmlMarkupContent(
      'markdown',
      'The track element allows authors to specify explicit external timed text'
        ' tracks for media elements. It does not represent anything on its own.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('default',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute indicates that the track should be enabled unless the use'
            'r\'s preferences indicate that another track is more appropriate. This m'
            'ay only be used on one `track` element per media element.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('kind',
        description: HtmlMarkupContent(
          'markdown',
          'How the text track is meant to be used. If omitted the default kind is `'
            'subtitles`. If the attribute is not present, it will use the `subtitles`'
            '. If the attribute contains an invalid value, it will use `metadata`. (V'
            'ersions of Chrome earlier than 52 treated an invalid value as `subtitles'
            '`.) The following keywords are allowed:\n\n*   `subtitles`\n    *   Subt'
            'itles provide translation of content that cannot be understood by the vi'
            'ewer. For example dialogue or text that is not English in an English lan'
            'guage film.\n    *   Subtitles may contain additional content, usually e'
            'xtra background information. For example the text at the beginning of th'
            'e Star Wars films, or the date, time, and location of a scene.\n*   `cap'
            'tions`\n    *   Closed captions provide a transcription and possibly a t'
            'ranslation of audio.\n    *   It may include important non-verbal inform'
            'ation such as music cues or sound effects. It may indicate the cue\'s so'
            'urce (e.g. music, text, character).\n    *   Suitable for users who are '
            'deaf or when the sound is muted.\n*   `descriptions`\n    *   Textual de'
            'scription of the video content.\n    *   Suitable for users who are blin'
            'd or where the video cannot be seen.\n*   `chapters`\n    *   Chapter ti'
            'tles are intended to be used when the user is navigating the media resou'
            'rce.\n*   `metadata`\n    *   Tracks used by scripts. Not visible to the'
            ' user.',
        ),
        valueSet: 'tk',
      ),
      HtmlAttributeData('label',
        description: HtmlMarkupContent(
          'markdown',
          'A user-readable title of the text track which is used by the browser whe'
            'n listing available text tracks.',
        ),
      ),
      HtmlAttributeData('src',
        description: HtmlMarkupContent(
          'markdown',
          'Address of the track (`.vtt` file). Must be a valid URL. This attribute '
            'must be specified and its URL value must have the same origin as the doc'
            'ument — unless the [`<audio>`](https://developer.mozilla.org/en-US/docs/'
            'Web/HTML/Element/audio "The HTML <audio> element is used to embed sound '
            'content in documents. It may contain one or more audio sources, represen'
            'ted using the src attribute or the <source> element: the browser will ch'
            'oose the most suitable one. It can also be the destination for streamed '
            'media, using a MediaStream.") or [`<video>`](https://developer.mozilla.o'
            'rg/en-US/docs/Web/HTML/Element/video "The HTML Video element (<video>) e'
            'mbeds a media player which supports video playback into the document.") '
            'parent element of the `track` element has a [`crossorigin`](https://deve'
            'loper.mozilla.org/en-US/docs/Web/HTML/CORS_settings_attributes) attribut'
            'e.',
        ),
      ),
      HtmlAttributeData('srclang',
        description: HtmlMarkupContent(
          'markdown',
          'Language of the track text data. It must be a valid [BCP 47](https://r12'
            'a.github.io/app-subtags/) language tag. If the `kind` attribute is set t'
            'o `subtitles,` then `srclang` must be defined.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/track'),
    ],
  ),
  HtmlTagData('map',
    description: HtmlMarkupContent(
      'markdown',
      'The map element, in conjunction with an img element and any area element'
        ' descendants, defines an image map. The element represents its children.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('name',
        description: HtmlMarkupContent(
          'markdown',
          'The name attribute gives the map a name so that it can be referenced. Th'
            'e attribute must be present and must have a non-empty value with no spac'
            'e characters. The value of the name attribute must not be a compatibilit'
            'y-caseless match for the value of the name attribute of another map elem'
            'ent in the same document. If the id attribute is also specified, both at'
            'tributes must have the same value.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/map'),
    ],
  ),
  HtmlTagData('area',
    isVoid: true,
    description: HtmlMarkupContent(
      'markdown',
      'The area element represents either a hyperlink with some text and a corr'
        'esponding area on an image map, or a dead area on an image map.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('alt'),
      HtmlAttributeData('coords'),
      HtmlAttributeData('shape',
        valueSet: 'sh',
      ),
      HtmlAttributeData('href'),
      HtmlAttributeData('target',
        valueSet: 'target',
      ),
      HtmlAttributeData('download'),
      HtmlAttributeData('ping'),
      HtmlAttributeData('rel'),
      HtmlAttributeData('hreflang'),
      HtmlAttributeData('type'),
      HtmlAttributeData('accesskey',
        description: HtmlMarkupContent(
          'markdown',
          'Specifies a keyboard navigation accelerator for the element. Pressing AL'
            'T or a similar key in association with the specified character selects t'
            'he form control correlated with that key sequence. Page designers are fo'
            'rewarned to avoid key sequences already bound to browsers. This attribut'
            'e is global since HTML5.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/area'),
    ],
  ),
  HtmlTagData('table',
    description: HtmlMarkupContent(
      'markdown',
      'The table element represents data with more than one dimension, in the f'
        'orm of a table.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('border'),
      HtmlAttributeData('align',
        description: HtmlMarkupContent(
          'markdown',
          'This enumerated attribute indicates how the table must be aligned inside'
            ' the containing document. It may have the following values:\n\n*   left:'
            ' the table is displayed on the left side of the document;\n*   center: t'
            'he table is displayed in the center of the document;\n*   right: the tab'
            'le is displayed on the right side of the document.\n\n**Usage Note**\n\n'
            '*   **Do not use this attribute**, as it has been deprecated. The [`<tab'
            'le>`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/table "T'
            'he HTML <table> element represents tabular data — that is, information p'
            'resented in a two-dimensional table comprised of rows and columns of cel'
            'ls containing data.") element should be styled using [CSS](https://devel'
            'oper.mozilla.org/en-US/docs/CSS). Set [`margin-left`](https://developer.'
            'mozilla.org/en-US/docs/Web/CSS/margin-left "The margin-left CSS property'
            ' sets the margin area on the left side of an element. A positive value p'
            'laces it farther from its neighbors, while a negative value places it cl'
            'oser.") and [`margin-right`](https://developer.mozilla.org/en-US/docs/We'
            'b/CSS/margin-right "The margin-right CSS property sets the margin area o'
            'n the right side of an element. A positive value places it farther from '
            'its neighbors, while a negative value places it closer.") to `auto` or ['
            '`margin`](https://developer.mozilla.org/en-US/docs/Web/CSS/margin "The m'
            'argin CSS property sets the margin area on all four sides of an element.'
            ' It is a shorthand for margin-top, margin-right, margin-bottom, and marg'
            'in-left.") to `0 auto` to achieve an effect that is similar to the align'
            ' attribute.\n*   Prior to Firefox 4, Firefox also supported the `middle`'
            ', `absmiddle`, and `abscenter` values as synonyms of `center`, in quirks'
            ' mode only.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/table'),
    ],
  ),
  HtmlTagData('caption',
    description: HtmlMarkupContent(
      'markdown',
      'The caption element represents the title of the table that is its parent'
        ', if it has a parent and that is a table element.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('align',
        description: HtmlMarkupContent(
          'markdown',
          'This enumerated attribute indicates how the caption must be aligned with'
            ' respect to the table. It may have one of the following values:\n\n`left'
            '`\n\nThe caption is displayed to the left of the table.\n\n`top`\n\nThe '
            'caption is displayed above the table.\n\n`right`\n\nThe caption is displ'
            'ayed to the right of the table.\n\n`bottom`\n\nThe caption is displayed '
            'below the table.\n\n**Usage note:** Do not use this attribute, as it has'
            ' been deprecated. The [`<caption>`](https://developer.mozilla.org/en-US/'
            'docs/Web/HTML/Element/caption "The HTML Table Caption element (<caption>'
            ') specifies the caption (or title) of a table, and if used is always the'
            ' first child of a <table>.") element should be styled using the [CSS](ht'
            'tps://developer.mozilla.org/en-US/docs/CSS) properties [`caption-side`]('
            'https://developer.mozilla.org/en-US/docs/Web/CSS/caption-side "The capti'
            'on-side CSS property puts the content of a table\'s <caption> on the spe'
            'cified side. The values are relative to the writing-mode of the table.")'
            ' and [`text-align`](https://developer.mozilla.org/en-US/docs/Web/CSS/tex'
            't-align "The text-align CSS property sets the horizontal alignment of an'
            ' inline or table-cell box. This means it works like vertical-align but i'
            'n the horizontal direction.").',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/caption'),
    ],
  ),
  HtmlTagData('colgroup',
    description: HtmlMarkupContent(
      'markdown',
      'The colgroup element represents a group of one or more columns in the ta'
        'ble that is its parent, if it has a parent and that is a table element.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('span'),
      HtmlAttributeData('align',
        description: HtmlMarkupContent(
          'markdown',
          'This enumerated attribute specifies how horizontal alignment of each col'
            'umn cell content will be handled. Possible values are:\n\n*   `left`, al'
            'igning the content to the left of the cell\n*   `center`, centering the '
            'content in the cell\n*   `right`, aligning the content to the right of t'
            'he cell\n*   `justify`, inserting spaces into the textual content so tha'
            't the content is justified in the cell\n*   `char`, aligning the textual'
            ' content on a special character with a minimal offset, defined by the [`'
            'char`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/col#att'
            'r-char) and [`charoff`](https://developer.mozilla.org/en-US/docs/Web/HTM'
            'L/Element/col#attr-charoff) attributes Unimplemented (see [bug 2212](htt'
            'ps://bugzilla.mozilla.org/show_bug.cgi?id=2212 "character alignment not '
            'implemented (align=char, charoff=, text-align:<string>)")).\n\nIf this a'
            'ttribute is not set, the `left` value is assumed. The descendant [`<col>'
            '`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/col "The HT'
            'ML <col> element defines a column within a table and is used for definin'
            'g common semantics on all common cells. It is generally found within a <'
            'colgroup> element.") elements may override this value using their own [`'
            'align`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/col#at'
            'tr-align) attribute.\n\n**Note:** Do not use this attribute as it is obs'
            'olete (not supported) in the latest standard.\n\n*   To achieve the same'
            ' effect as the `left`, `center`, `right` or `justify` values:\n    *   D'
            'o not try to set the [`text-align`](https://developer.mozilla.org/en-US/'
            'docs/Web/CSS/text-align "The text-align CSS property sets the horizontal'
            ' alignment of an inline or table-cell box. This means it works like vert'
            'ical-align but in the horizontal direction.") property on a selector giv'
            'ing a [`<colgroup>`](https://developer.mozilla.org/en-US/docs/Web/HTML/E'
            'lement/colgroup "The HTML <colgroup> element defines a group of columns '
            'within a table.") element. Because [`<td>`](https://developer.mozilla.or'
            'g/en-US/docs/Web/HTML/Element/td "The HTML <td> element defines a cell o'
            'f a table that contains data. It participates in the table model.") elem'
            'ents are not descendant of the [`<colgroup>`](https://developer.mozilla.'
            'org/en-US/docs/Web/HTML/Element/colgroup "The HTML <colgroup> element de'
            'fines a group of columns within a table.") element, they won\'t inherit '
            'it.\n    *   If the table doesn\'t use a [`colspan`](https://developer.m'
            'ozilla.org/en-US/docs/Web/HTML/Element/td#attr-colspan) attribute, use o'
            'ne `td:nth-child(an+b)` CSS selector per column, where a is the total nu'
            'mber of the columns in the table and b is the ordinal position of this c'
            'olumn in the table. Only after this selector the [`text-align`](https://'
            'developer.mozilla.org/en-US/docs/Web/CSS/text-align "The text-align CSS '
            'property sets the horizontal alignment of an inline or table-cell box. T'
            'his means it works like vertical-align but in the horizontal direction."'
            ') property can be used.\n    *   If the table does use a [`colspan`](htt'
            'ps://developer.mozilla.org/en-US/docs/Web/HTML/Element/td#attr-colspan) '
            'attribute, the effect can be achieved by combining adequate CSS attribut'
            'e selectors like `[colspan=n]`, though this is not trivial.\n*   To achi'
            'eve the same effect as the `char` value, in CSS3, you can use the value '
            'of the [`char`](https://developer.mozilla.org/en-US/docs/Web/HTML/Elemen'
            't/colgroup#attr-char) as the value of the [`text-align`](https://develop'
            'er.mozilla.org/en-US/docs/Web/CSS/text-align "The text-align CSS propert'
            'y sets the horizontal alignment of an inline or table-cell box. This mea'
            'ns it works like vertical-align but in the horizontal direction.") prope'
            'rty Unimplemented.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/colgroup'),
    ],
  ),
  HtmlTagData('col',
    isVoid: true,
    description: HtmlMarkupContent(
      'markdown',
      'If a col element has a parent and that is a colgroup element that itself'
        ' has a parent that is a table element, then the col element represents o'
        'ne or more columns in the column group represented by that colgroup.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('span'),
      HtmlAttributeData('align',
        description: HtmlMarkupContent(
          'markdown',
          'This enumerated attribute specifies how horizontal alignment of each col'
            'umn cell content will be handled. Possible values are:\n\n*   `left`, al'
            'igning the content to the left of the cell\n*   `center`, centering the '
            'content in the cell\n*   `right`, aligning the content to the right of t'
            'he cell\n*   `justify`, inserting spaces into the textual content so tha'
            't the content is justified in the cell\n*   `char`, aligning the textual'
            ' content on a special character with a minimal offset, defined by the [`'
            'char`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/col#att'
            'r-char) and [`charoff`](https://developer.mozilla.org/en-US/docs/Web/HTM'
            'L/Element/col#attr-charoff) attributes Unimplemented (see [bug 2212](htt'
            'ps://bugzilla.mozilla.org/show_bug.cgi?id=2212 "character alignment not '
            'implemented (align=char, charoff=, text-align:<string>)")).\n\nIf this a'
            'ttribute is not set, its value is inherited from the [`align`](https://d'
            'eveloper.mozilla.org/en-US/docs/Web/HTML/Element/colgroup#attr-align) of'
            ' the [`<colgroup>`](https://developer.mozilla.org/en-US/docs/Web/HTML/El'
            'ement/colgroup "The HTML <colgroup> element defines a group of columns w'
            'ithin a table.") element this `<col>` element belongs too. If there are '
            'none, the `left` value is assumed.\n\n**Note:** Do not use this attribut'
            'e as it is obsolete (not supported) in the latest standard.\n\n*   To ac'
            'hieve the same effect as the `left`, `center`, `right` or `justify` valu'
            'es:\n    *   Do not try to set the [`text-align`](https://developer.mozi'
            'lla.org/en-US/docs/Web/CSS/text-align "The text-align CSS property sets '
            'the horizontal alignment of an inline or table-cell box. This means it w'
            'orks like vertical-align but in the horizontal direction.") property on '
            'a selector giving a [`<col>`](https://developer.mozilla.org/en-US/docs/W'
            'eb/HTML/Element/col "The HTML <col> element defines a column within a ta'
            'ble and is used for defining common semantics on all common cells. It is'
            ' generally found within a <colgroup> element.") element. Because [`<td>`'
            '](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/td "The HTML'
            ' <td> element defines a cell of a table that contains data. It participa'
            'tes in the table model.") elements are not descendant of the [`<col>`](h'
            'ttps://developer.mozilla.org/en-US/docs/Web/HTML/Element/col "The HTML <'
            'col> element defines a column within a table and is used for defining co'
            'mmon semantics on all common cells. It is generally found within a <colg'
            'roup> element.") element, they won\'t inherit it.\n    *   If the table '
            'doesn\'t use a [`colspan`](https://developer.mozilla.org/en-US/docs/Web/'
            'HTML/Element/td#attr-colspan) attribute, use the `td:nth-child(an+b)` CS'
            'S selector. Set `a` to zero and `b` to the position of the column in the'
            ' table, e.g. `td:nth-child(2) { text-align: right; }` to right-align the'
            ' second column.\n    *   If the table does use a [`colspan`](https://dev'
            'eloper.mozilla.org/en-US/docs/Web/HTML/Element/td#attr-colspan) attribut'
            'e, the effect can be achieved by combining adequate CSS attribute select'
            'ors like `[colspan=n]`, though this is not trivial.\n*   To achieve the '
            'same effect as the `char` value, in CSS3, you can use the value of the ['
            '`char`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/col#at'
            'tr-char) as the value of the [`text-align`](https://developer.mozilla.or'
            'g/en-US/docs/Web/CSS/text-align "The text-align CSS property sets the ho'
            'rizontal alignment of an inline or table-cell box. This means it works l'
            'ike vertical-align but in the horizontal direction.") property Unimpleme'
            'nted.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/col'),
    ],
  ),
  HtmlTagData('tbody',
    description: HtmlMarkupContent(
      'markdown',
      'The tbody element represents a block of rows that consist of a body of d'
        'ata for the parent table element, if the tbody element has a parent and '
        'it is a table.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('align',
        description: HtmlMarkupContent(
          'markdown',
          'This enumerated attribute specifies how horizontal alignment of each cel'
            'l content will be handled. Possible values are:\n\n*   `left`, aligning '
            'the content to the left of the cell\n*   `center`, centering the content'
            ' in the cell\n*   `right`, aligning the content to the right of the cell'
            '\n*   `justify`, inserting spaces into the textual content so that the c'
            'ontent is justified in the cell\n*   `char`, aligning the textual conten'
            't on a special character with a minimal offset, defined by the [`char`]('
            'https://developer.mozilla.org/en-US/docs/Web/HTML/Element/tbody#attr-cha'
            'r) and [`charoff`](https://developer.mozilla.org/en-US/docs/Web/HTML/Ele'
            'ment/tbody#attr-charoff) attributes.\n\nIf this attribute is not set, th'
            'e `left` value is assumed.\n\n**Note:** Do not use this attribute as it '
            'is obsolete (not supported) in the latest standard.\n\n*   To achieve th'
            'e same effect as the `left`, `center`, `right` or `justify` values, use '
            'the CSS [`text-align`](https://developer.mozilla.org/en-US/docs/Web/CSS/'
            'text-align "The text-align CSS property sets the horizontal alignment of'
            ' an inline or table-cell box. This means it works like vertical-align bu'
            't in the horizontal direction.") property on it.\n*   To achieve the sam'
            'e effect as the `char` value, in CSS3, you can use the value of the [`ch'
            'ar`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/tbody#att'
            'r-char) as the value of the [`text-align`](https://developer.mozilla.org'
            '/en-US/docs/Web/CSS/text-align "The text-align CSS property sets the hor'
            'izontal alignment of an inline or table-cell box. This means it works li'
            'ke vertical-align but in the horizontal direction.") property Unimplemen'
            'ted.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/tbody'),
    ],
  ),
  HtmlTagData('thead',
    description: HtmlMarkupContent(
      'markdown',
      'The thead element represents the block of rows that consist of the colum'
        'n labels (headers) for the parent table element, if the thead element ha'
        's a parent and it is a table.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('align',
        description: HtmlMarkupContent(
          'markdown',
          'This enumerated attribute specifies how horizontal alignment of each cel'
            'l content will be handled. Possible values are:\n\n*   `left`, aligning '
            'the content to the left of the cell\n*   `center`, centering the content'
            ' in the cell\n*   `right`, aligning the content to the right of the cell'
            '\n*   `justify`, inserting spaces into the textual content so that the c'
            'ontent is justified in the cell\n*   `char`, aligning the textual conten'
            't on a special character with a minimal offset, defined by the [`char`]('
            'https://developer.mozilla.org/en-US/docs/Web/HTML/Element/thead#attr-cha'
            'r) and [`charoff`](https://developer.mozilla.org/en-US/docs/Web/HTML/Ele'
            'ment/thead#attr-charoff) attributes Unimplemented (see [bug 2212](https:'
            '//bugzilla.mozilla.org/show_bug.cgi?id=2212 "character alignment not imp'
            'lemented (align=char, charoff=, text-align:<string>)")).\n\nIf this attr'
            'ibute is not set, the `left` value is assumed.\n\n**Note:** Do not use t'
            'his attribute as it is obsolete (not supported) in the latest standard.'
            '\n\n*   To achieve the same effect as the `left`, `center`, `right` or `'
            'justify` values, use the CSS [`text-align`](https://developer.mozilla.or'
            'g/en-US/docs/Web/CSS/text-align "The text-align CSS property sets the ho'
            'rizontal alignment of an inline or table-cell box. This means it works l'
            'ike vertical-align but in the horizontal direction.") property on it.\n*'
            '   To achieve the same effect as the `char` value, in CSS3, you can use '
            'the value of the [`char`](https://developer.mozilla.org/en-US/docs/Web/H'
            'TML/Element/thead#attr-char) as the value of the [`text-align`](https://'
            'developer.mozilla.org/en-US/docs/Web/CSS/text-align "The text-align CSS '
            'property sets the horizontal alignment of an inline or table-cell box. T'
            'his means it works like vertical-align but in the horizontal direction."'
            ') property Unimplemented.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/thead'),
    ],
  ),
  HtmlTagData('tfoot',
    description: HtmlMarkupContent(
      'markdown',
      'The tfoot element represents the block of rows that consist of the colum'
        'n summaries (footers) for the parent table element, if the tfoot element'
        ' has a parent and it is a table.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('align',
        description: HtmlMarkupContent(
          'markdown',
          'This enumerated attribute specifies how horizontal alignment of each cel'
            'l content will be handled. Possible values are:\n\n*   `left`, aligning '
            'the content to the left of the cell\n*   `center`, centering the content'
            ' in the cell\n*   `right`, aligning the content to the right of the cell'
            '\n*   `justify`, inserting spaces into the textual content so that the c'
            'ontent is justified in the cell\n*   `char`, aligning the textual conten'
            't on a special character with a minimal offset, defined by the [`char`]('
            'https://developer.mozilla.org/en-US/docs/Web/HTML/Element/tbody#attr-cha'
            'r) and [`charoff`](https://developer.mozilla.org/en-US/docs/Web/HTML/Ele'
            'ment/tbody#attr-charoff) attributes Unimplemented (see [bug 2212](https:'
            '//bugzilla.mozilla.org/show_bug.cgi?id=2212 "character alignment not imp'
            'lemented (align=char, charoff=, text-align:<string>)")).\n\nIf this attr'
            'ibute is not set, the `left` value is assumed.\n\n**Note:** Do not use t'
            'his attribute as it is obsolete (not supported) in the latest standard.'
            '\n\n*   To achieve the same effect as the `left`, `center`, `right` or `'
            'justify` values, use the CSS [`text-align`](https://developer.mozilla.or'
            'g/en-US/docs/Web/CSS/text-align "The text-align CSS property sets the ho'
            'rizontal alignment of an inline or table-cell box. This means it works l'
            'ike vertical-align but in the horizontal direction.") property on it.\n*'
            '   To achieve the same effect as the `char` value, in CSS3, you can use '
            'the value of the [`char`](https://developer.mozilla.org/en-US/docs/Web/H'
            'TML/Element/tfoot#attr-char) as the value of the [`text-align`](https://'
            'developer.mozilla.org/en-US/docs/Web/CSS/text-align "The text-align CSS '
            'property sets the horizontal alignment of an inline or table-cell box. T'
            'his means it works like vertical-align but in the horizontal direction."'
            ') property Unimplemented.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/tfoot'),
    ],
  ),
  HtmlTagData('tr',
    description: HtmlMarkupContent(
      'markdown',
      'The tr element represents a row of cells in a table.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('align',
        description: HtmlMarkupContent(
          'markdown',
          'A [`DOMString`](https://developer.mozilla.org/en-US/docs/Web/API/DOMStri'
            'ng "DOMString is a UTF-16 String. As JavaScript already uses such string'
            's, DOMString is mapped directly to a String.") which specifies how the c'
            'ell\'s context should be aligned horizontally within the cells in the ro'
            'w; this is shorthand for using `align` on every cell in the row individu'
            'ally. Possible values are:\n\n`left`\n\nAlign the content of each cell a'
            't its left edge.\n\n`center`\n\nCenter the contents of each cell between'
            ' their left and right edges.\n\n`right`\n\nAlign the content of each cel'
            'l at its right edge.\n\n`justify`\n\nWiden whitespaces within the text o'
            'f each cell so that the text fills the full width of each cell (full jus'
            'tification).\n\n`char`\n\nAlign each cell in the row on a specific chara'
            'cter (such that each row in the column that is configured this way will '
            'horizontally align its cells on that character). This uses the [`char`]('
            'https://developer.mozilla.org/en-US/docs/Web/HTML/Element/tr#attr-char) '
            'and [`charoff`](https://developer.mozilla.org/en-US/docs/Web/HTML/Elemen'
            't/tr#attr-charoff) to establish the alignment character (typically "." o'
            'r "," when aligning numerical data) and the number of characters that sh'
            'ould follow the alignment character. This alignment type was never widel'
            'y supported.\n\nIf no value is expressly set for `align`, the parent nod'
            'e\'s value is inherited.\n\nInstead of using the obsolete `align` attrib'
            'ute, you should instead use the CSS [`text-align`](https://developer.moz'
            'illa.org/en-US/docs/Web/CSS/text-align "The text-align CSS property sets'
            ' the horizontal alignment of an inline or table-cell box. This means it '
            'works like vertical-align but in the horizontal direction.") property to'
            ' establish `left`, `center`, `right`, or `justify` alignment for the row'
            '\'s cells. To apply character-based alignment, set the CSS [`text-align`'
            '](https://developer.mozilla.org/en-US/docs/Web/CSS/text-align "The text-'
            'align CSS property sets the horizontal alignment of an inline or table-c'
            'ell box. This means it works like vertical-align but in the horizontal d'
            'irection.") property to the alignment character (such as `"."` or `","`)'
            '.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/tr'),
    ],
  ),
  HtmlTagData('td',
    description: HtmlMarkupContent(
      'markdown',
      'The td element represents a data cell in a table.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('colspan'),
      HtmlAttributeData('rowspan'),
      HtmlAttributeData('headers'),
      HtmlAttributeData('abbr',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute contains a short abbreviated description of the cell\'s c'
            'ontent. Some user-agents, such as speech readers, may present this descr'
            'iption before the content itself.\n\n**Note:** Do not use this attribute'
            ' as it is obsolete in the latest standard. Alternatively, you can put th'
            'e abbreviated description inside the cell and place the long content in '
            'the **title** attribute.',
        ),
      ),
      HtmlAttributeData('align',
        description: HtmlMarkupContent(
          'markdown',
          'This enumerated attribute specifies how the cell content\'s horizontal a'
            'lignment will be handled. Possible values are:\n\n*   `left`: The conten'
            't is aligned to the left of the cell.\n*   `center`: The content is cent'
            'ered in the cell.\n*   `right`: The content is aligned to the right of t'
            'he cell.\n*   `justify` (with text only): The content is stretched out i'
            'nside the cell so that it covers its entire width.\n*   `char` (with tex'
            't only): The content is aligned to a character inside the `<th>` element'
            ' with minimal offset. This character is defined by the [`char`](https://'
            'developer.mozilla.org/en-US/docs/Web/HTML/Element/td#attr-char) and [`ch'
            'aroff`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/td#att'
            'r-charoff) attributes Unimplemented (see [bug 2212](https://bugzilla.moz'
            'illa.org/show_bug.cgi?id=2212 "character alignment not implemented (alig'
            'n=char, charoff=, text-align:<string>)")).\n\nThe default value when thi'
            's attribute is not specified is `left`.\n\n**Note:** Do not use this att'
            'ribute as it is obsolete in the latest standard.\n\n*   To achieve the s'
            'ame effect as the `left`, `center`, `right` or `justify` values, apply t'
            'he CSS [`text-align`](https://developer.mozilla.org/en-US/docs/Web/CSS/t'
            'ext-align "The text-align CSS property sets the horizontal alignment of '
            'an inline or table-cell box. This means it works like vertical-align but'
            ' in the horizontal direction.") property to the element.\n*   To achieve'
            ' the same effect as the `char` value, give the [`text-align`](https://de'
            'veloper.mozilla.org/en-US/docs/Web/CSS/text-align "The text-align CSS pr'
            'operty sets the horizontal alignment of an inline or table-cell box. Thi'
            's means it works like vertical-align but in the horizontal direction.") '
            'property the same value you would use for the [`char`](https://developer'
            '.mozilla.org/en-US/docs/Web/HTML/Element/td#attr-char). Unimplemented in'
            ' CSS3.',
        ),
      ),
      HtmlAttributeData('axis',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute contains a list of space-separated strings. Each string i'
            's the `id` of a group of cells that this header applies to.\n\n**Note:**'
            ' Do not use this attribute as it is obsolete in the latest standard.',
        ),
      ),
      HtmlAttributeData('bgcolor',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute defines the background color of each cell in a column. It'
            ' consists of a 6-digit hexadecimal code as defined in [sRGB](https://www'
            '.w3.org/Graphics/Color/sRGB) and is prefixed by \'#\'. This attribute ma'
            'y be used with one of sixteen predefined color strings:\n\n \n\n`black` '
            '= "#000000"\n\n \n\n`green` = "#008000"\n\n \n\n`silver` = "#C0C0C0"\n\n'
            ' \n\n`lime` = "#00FF00"\n\n \n\n`gray` = "#808080"\n\n \n\n`olive` = "#8'
            '08000"\n\n \n\n`white` = "#FFFFFF"\n\n \n\n`yellow` = "#FFFF00"\n\n \n\n'
            '`maroon` = "#800000"\n\n \n\n`navy` = "#000080"\n\n \n\n`red` = "#FF0000'
            '"\n\n \n\n`blue` = "#0000FF"\n\n \n\n`purple` = "#800080"\n\n \n\n`teal`'
            ' = "#008080"\n\n \n\n`fuchsia` = "#FF00FF"\n\n \n\n`aqua` = "#00FFFF"\n'
            '\n**Note:** Do not use this attribute, as it is non-standard and only im'
            'plemented in some versions of Microsoft Internet Explorer: The [`<td>`]('
            'https://developer.mozilla.org/en-US/docs/Web/HTML/Element/td "The HTML <'
            'td> element defines a cell of a table that contains data. It participate'
            's in the table model.") element should be styled using [CSS](https://dev'
            'eloper.mozilla.org/en-US/docs/CSS). To create a similar effect use the ['
            '`background-color`](https://developer.mozilla.org/en-US/docs/Web/CSS/bac'
            'kground-color "The background-color CSS property sets the background col'
            'or of an element.") property in [CSS](https://developer.mozilla.org/en-U'
            'S/docs/CSS) instead.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/td'),
    ],
  ),
  HtmlTagData('th',
    description: HtmlMarkupContent(
      'markdown',
      'The th element represents a header cell in a table.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('colspan'),
      HtmlAttributeData('rowspan'),
      HtmlAttributeData('headers'),
      HtmlAttributeData('scope',
        valueSet: 's',
      ),
      HtmlAttributeData('sorted'),
      HtmlAttributeData('abbr',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute contains a short abbreviated description of the cell\'s c'
            'ontent. Some user-agents, such as speech readers, may present this descr'
            'iption before the content itself.',
        ),
      ),
      HtmlAttributeData('align',
        description: HtmlMarkupContent(
          'markdown',
          'This enumerated attribute specifies how the cell content\'s horizontal a'
            'lignment will be handled. Possible values are:\n\n*   `left`: The conten'
            't is aligned to the left of the cell.\n*   `center`: The content is cent'
            'ered in the cell.\n*   `right`: The content is aligned to the right of t'
            'he cell.\n*   `justify` (with text only): The content is stretched out i'
            'nside the cell so that it covers its entire width.\n*   `char` (with tex'
            't only): The content is aligned to a character inside the `<th>` element'
            ' with minimal offset. This character is defined by the [`char`](https://'
            'developer.mozilla.org/en-US/docs/Web/HTML/Element/th#attr-char) and [`ch'
            'aroff`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/th#att'
            'r-charoff) attributes.\n\nThe default value when this attribute is not s'
            'pecified is `left`.\n\n**Note:** Do not use this attribute as it is obso'
            'lete in the latest standard.\n\n*   To achieve the same effect as the `l'
            'eft`, `center`, `right` or `justify` values, apply the CSS [`text-align`'
            '](https://developer.mozilla.org/en-US/docs/Web/CSS/text-align "The text-'
            'align CSS property sets the horizontal alignment of an inline or table-c'
            'ell box. This means it works like vertical-align but in the horizontal d'
            'irection.") property to the element.\n*   To achieve the same effect as '
            'the `char` value, give the [`text-align`](https://developer.mozilla.org/'
            'en-US/docs/Web/CSS/text-align "The text-align CSS property sets the hori'
            'zontal alignment of an inline or table-cell box. This means it works lik'
            'e vertical-align but in the horizontal direction.") property the same va'
            'lue you would use for the [`char`](https://developer.mozilla.org/en-US/d'
            'ocs/Web/HTML/Element/th#attr-char). Unimplemented in CSS3.',
        ),
      ),
      HtmlAttributeData('axis',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute contains a list of space-separated strings. Each string i'
            's the `id` of a group of cells that this header applies to.\n\n**Note:**'
            ' Do not use this attribute as it is obsolete in the latest standard: use'
            ' the [`scope`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element'
            '/th#attr-scope) attribute instead.',
        ),
      ),
      HtmlAttributeData('bgcolor',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute defines the background color of each cell in a column. It'
            ' consists of a 6-digit hexadecimal code as defined in [sRGB](https://www'
            '.w3.org/Graphics/Color/sRGB) and is prefixed by \'#\'. This attribute ma'
            'y be used with one of sixteen predefined color strings:\n\n \n\n`black` '
            '= "#000000"\n\n \n\n`green` = "#008000"\n\n \n\n`silver` = "#C0C0C0"\n\n'
            ' \n\n`lime` = "#00FF00"\n\n \n\n`gray` = "#808080"\n\n \n\n`olive` = "#8'
            '08000"\n\n \n\n`white` = "#FFFFFF"\n\n \n\n`yellow` = "#FFFF00"\n\n \n\n'
            '`maroon` = "#800000"\n\n \n\n`navy` = "#000080"\n\n \n\n`red` = "#FF0000'
            '"\n\n \n\n`blue` = "#0000FF"\n\n \n\n`purple` = "#800080"\n\n \n\n`teal`'
            ' = "#008080"\n\n \n\n`fuchsia` = "#FF00FF"\n\n \n\n`aqua` = "#00FFFF"\n'
            '\n**Note:** Do not use this attribute, as it is non-standard and only im'
            'plemented in some versions of Microsoft Internet Explorer: The [`<th>`]('
            'https://developer.mozilla.org/en-US/docs/Web/HTML/Element/th "The HTML <'
            'th> element defines a cell as header of a group of table cells. The exac'
            't nature of this group is defined by the scope and headers attributes.")'
            ' element should be styled using [CSS](https://developer.mozilla.org/en-U'
            'S/docs/Web/CSS). To create a similar effect use the [`background-color`]'
            '(https://developer.mozilla.org/en-US/docs/Web/CSS/background-color "The '
            'background-color CSS property sets the background color of an element.")'
            ' property in [CSS](https://developer.mozilla.org/en-US/docs/Web/CSS) ins'
            'tead.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/th'),
    ],
  ),
  HtmlTagData('form',
    description: HtmlMarkupContent(
      'markdown',
      'The form element represents a collection of form-associated elements, so'
        'me of which can represent editable values that can be submitted to a ser'
        'ver for processing.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('accept-charset',
        description: HtmlMarkupContent(
          'markdown',
          'A space- or comma-delimited list of character encodings that the server '
            'accepts. The browser uses them in the order in which they are listed. Th'
            'e default value, the reserved string `"UNKNOWN"`, indicates the same enc'
            'oding as that of the document containing the form element.  \nIn previou'
            's versions of HTML, the different character encodings could be delimited'
            ' by spaces or commas. In HTML5, only spaces are allowed as delimiters.',
        ),
      ),
      HtmlAttributeData('action',
        description: HtmlMarkupContent(
          'markdown',
          'The URI of a program that processes the form information. This value can'
            ' be overridden by a [`formaction`](https://developer.mozilla.org/en-US/d'
            'ocs/Web/HTML/Element/button#attr-formaction) attribute on a [`<button>`]'
            '(https://developer.mozilla.org/en-US/docs/Web/HTML/Element/button "The H'
            'TML <button> element represents a clickable button, which can be used in'
            ' forms or anywhere in a document that needs simple, standard button func'
            'tionality.") or [`<input>`](https://developer.mozilla.org/en-US/docs/Web'
            '/HTML/Element/input "The HTML <input> element is used to create interact'
            'ive controls for web-based forms in order to accept data from the user; '
            'a wide variety of types of input data and control widgets are available,'
            ' depending on the device and user agent.") element.',
        ),
      ),
      HtmlAttributeData('autocomplete',
        description: HtmlMarkupContent(
          'markdown',
          'Indicates whether input elements can by default have their values automa'
            'tically completed by the browser. This setting can be overridden by an `'
            'autocomplete` attribute on an element belonging to the form. Possible va'
            'lues are:\n\n*   `off`: The user must explicitly enter a value into each'
            ' field for every use, or the document provides its own auto-completion m'
            'ethod; the browser does not automatically complete entries.\n*   `on`: T'
            'he browser can automatically complete values based on values that the us'
            'er has previously entered in the form.\n\nFor most modern browsers (incl'
            'uding Firefox 38+, Google Chrome 34+, IE 11+) setting the autocomplete a'
            'ttribute will not prevent a browser\'s password manager from asking the '
            'user if they want to store login fields (username and password), if the '
            'user permits the storage the browser will autofill the login the next ti'
            'me the user visits the page. See [The autocomplete attribute and login f'
            'ields](https://developer.mozilla.org/en-US/docs/Web/Security/Securing_yo'
            'ur_site/Turning_off_form_autocompletion#The_autocomplete_attribute_and_l'
            'ogin_fields).\n**Note:** If you set `autocomplete` to `off` in a form be'
            'cause the document provides its own auto-completion, then you should als'
            'o set `autocomplete` to `off` for each of the form\'s `input` elements t'
            'hat the document can auto-complete. For details, see the note regarding '
            'Google Chrome in the [Browser Compatibility chart](#compatChart).',
        ),
        valueSet: 'o',
      ),
      HtmlAttributeData('enctype',
        description: HtmlMarkupContent(
          'markdown',
          'When the value of the `method` attribute is `post`, enctype is the [MIME'
            ' type](https://en.wikipedia.org/wiki/Mime_type) of content that is used '
            'to submit the form to the server. Possible values are:\n\n*   `applicati'
            'on/x-www-form-urlencoded`: The default value if the attribute is not spe'
            'cified.\n*   `multipart/form-data`: The value used for an [`<input>`](ht'
            'tps://developer.mozilla.org/en-US/docs/Web/HTML/Element/input "The HTML '
            '<input> element is used to create interactive controls for web-based for'
            'ms in order to accept data from the user; a wide variety of types of inp'
            'ut data and control widgets are available, depending on the device and u'
            'ser agent.") element with the `type` attribute set to "file".\n*   `text'
            '/plain`: (HTML5)\n\nThis value can be overridden by a [`formenctype`](ht'
            'tps://developer.mozilla.org/en-US/docs/Web/HTML/Element/button#attr-form'
            'enctype) attribute on a [`<button>`](https://developer.mozilla.org/en-US'
            '/docs/Web/HTML/Element/button "The HTML <button> element represents a cl'
            'ickable button, which can be used in forms or anywhere in a document tha'
            't needs simple, standard button functionality.") or [`<input>`](https://'
            'developer.mozilla.org/en-US/docs/Web/HTML/Element/input "The HTML <input'
            '> element is used to create interactive controls for web-based forms in '
            'order to accept data from the user; a wide variety of types of input dat'
            'a and control widgets are available, depending on the device and user ag'
            'ent.") element.',
        ),
        valueSet: 'et',
      ),
      HtmlAttributeData('method',
        description: HtmlMarkupContent(
          'markdown',
          'The [HTTP](https://developer.mozilla.org/en-US/docs/Web/HTTP) method tha'
            't the browser uses to submit the form. Possible values are:\n\n*   `post'
            '`: Corresponds to the HTTP [POST method](https://www.w3.org/Protocols/rf'
            'c2616/rfc2616-sec9.html#sec9.5) ; form data are included in the body of '
            'the form and sent to the server.\n*   `get`: Corresponds to the HTTP [GE'
            'T method](https://www.w3.org/Protocols/rfc2616/rfc2616-sec9.html#sec9.3)'
            '; form data are appended to the `action` attribute URI with a \'?\' as s'
            'eparator, and the resulting URI is sent to the server. Use this method w'
            'hen the form has no side-effects and contains only ASCII characters.\n* '
            '  `dialog`: Use when the form is inside a [`<dialog>`](https://developer'
            '.mozilla.org/en-US/docs/Web/HTML/Element/dialog "The HTML <dialog> eleme'
            'nt represents a dialog box or other interactive component, such as an in'
            'spector or window.") element to close the dialog when submitted.\n\nThis'
            ' value can be overridden by a [`formmethod`](https://developer.mozilla.o'
            'rg/en-US/docs/Web/HTML/Element/button#attr-formmethod) attribute on a [`'
            '<button>`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/but'
            'ton "The HTML <button> element represents a clickable button, which can '
            'be used in forms or anywhere in a document that needs simple, standard b'
            'utton functionality.") or [`<input>`](https://developer.mozilla.org/en-U'
            'S/docs/Web/HTML/Element/input "The HTML <input> element is used to creat'
            'e interactive controls for web-based forms in order to accept data from '
            'the user; a wide variety of types of input data and control widgets are '
            'available, depending on the device and user agent.") element.',
        ),
        valueSet: 'm',
      ),
      HtmlAttributeData('name',
        description: HtmlMarkupContent(
          'markdown',
          'The name of the form. In HTML 4, its use is deprecated (`id` should be u'
            'sed instead). It must be unique among the forms in a document and not ju'
            'st an empty string in HTML 5.',
        ),
      ),
      HtmlAttributeData('novalidate',
        description: HtmlMarkupContent(
          'markdown',
          'This Boolean attribute indicates that the form is not to be validated wh'
            'en submitted. If this attribute is not specified (and therefore the form'
            ' is validated), this default setting can be overridden by a [`formnovali'
            'date`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/button#'
            'attr-formnovalidate) attribute on a [`<button>`](https://developer.mozil'
            'la.org/en-US/docs/Web/HTML/Element/button "The HTML <button> element rep'
            'resents a clickable button, which can be used in forms or anywhere in a '
            'document that needs simple, standard button functionality.") or [`<input'
            '>`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/input "The'
            ' HTML <input> element is used to create interactive controls for web-bas'
            'ed forms in order to accept data from the user; a wide variety of types '
            'of input data and control widgets are available, depending on the device'
            ' and user agent.") element belonging to the form.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('target',
        description: HtmlMarkupContent(
          'markdown',
          'A name or keyword indicating where to display the response that is recei'
            'ved after submitting the form. In HTML 4, this is the name/keyword for a'
            ' frame. In HTML5, it is a name/keyword for a _browsing context_ (for exa'
            'mple, tab, window, or inline frame). The following keywords have special'
            ' meanings:\n\n*   `_self`: Load the response into the same HTML 4 frame '
            '(or HTML5 browsing context) as the current one. This value is the defaul'
            't if the attribute is not specified.\n*   `_blank`: Load the response in'
            'to a new unnamed HTML 4 window or HTML5 browsing context.\n*   `_parent`'
            ': Load the response into the HTML 4 frameset parent of the current frame'
            ', or HTML5 parent browsing context of the current one. If there is no pa'
            'rent, this option behaves the same way as `_self`.\n*   `_top`: HTML 4: '
            'Load the response into the full original window, and cancel all other fr'
            'ames. HTML5: Load the response into the top-level browsing context (i.e.'
            ', the browsing context that is an ancestor of the current one, and has n'
            'o parent). If there is no parent, this option behaves the same way as `_'
            'self`.\n*   _iframename_: The response is displayed in a named [`<iframe'
            '>`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/iframe "Th'
            'e HTML Inline Frame element (<iframe>) represents a nested browsing cont'
            'ext, embedding another HTML page into the current one.").\n\nHTML5: This'
            ' value can be overridden by a [`formtarget`](https://developer.mozilla.o'
            'rg/en-US/docs/Web/HTML/Element/button#attr-formtarget) attribute on a [`'
            '<button>`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/but'
            'ton "The HTML <button> element represents a clickable button, which can '
            'be used in forms or anywhere in a document that needs simple, standard b'
            'utton functionality.") or [`<input>`](https://developer.mozilla.org/en-U'
            'S/docs/Web/HTML/Element/input "The HTML <input> element is used to creat'
            'e interactive controls for web-based forms in order to accept data from '
            'the user; a wide variety of types of input data and control widgets are '
            'available, depending on the device and user agent.") element.',
        ),
        valueSet: 'target',
      ),
      HtmlAttributeData('accept',
        description: HtmlMarkupContent(
          'markdown',
          'A comma-separated list of content types that the server accepts.\n\n**Us'
            'age note:** This attribute has been removed in HTML5 and should no longe'
            'r be used. Instead, use the [`accept`](https://developer.mozilla.org/en-'
            'US/docs/Web/HTML/Element/input#attr-accept) attribute of the specific [`'
            '<input>`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/inpu'
            't "The HTML <input> element is used to create interactive controls for w'
            'eb-based forms in order to accept data from the user; a wide variety of '
            'types of input data and control widgets are available, depending on the '
            'device and user agent.") element.',
        ),
      ),
      HtmlAttributeData('autocapitalize',
        description: HtmlMarkupContent(
          'markdown',
          'This is a nonstandard attribute used by iOS Safari Mobile which controls'
            ' whether and how the text value for textual form control descendants sho'
            'uld be automatically capitalized as it is entered/edited by the user. If'
            ' the `autocapitalize` attribute is specified on an individual form contr'
            'ol descendant, it trumps the form-wide `autocapitalize` setting. The non'
            '-deprecated values are available in iOS 5 and later. The default value i'
            's `sentences`. Possible values are:\n\n*   `none`: Completely disables a'
            'utomatic capitalization\n*   `sentences`: Automatically capitalize the f'
            'irst letter of sentences.\n*   `words`: Automatically capitalize the fir'
            'st letter of words.\n*   `characters`: Automatically capitalize all char'
            'acters.\n*   `on`: Deprecated since iOS 5.\n*   `off`: Deprecated since '
            'iOS 5.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/form'),
    ],
  ),
  HtmlTagData('label',
    description: HtmlMarkupContent(
      'markdown',
      'The label element represents a caption in a user interface. The caption '
        'can be associated with a specific form control, known as the label eleme'
        'nt\'s labeled control, either using the for attribute, or by putting the'
        ' form control inside the label element itself.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('form',
        description: HtmlMarkupContent(
          'markdown',
          'The [`<form>`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element'
            '/form "The HTML <form> element represents a document section that contai'
            'ns interactive controls for submitting information to a web server.") el'
            'ement with which the label is associated (its _form owner_). If specifie'
            'd, the value of the attribute is the `id` of a [`<form>`](https://develo'
            'per.mozilla.org/en-US/docs/Web/HTML/Element/form "The HTML <form> elemen'
            't represents a document section that contains interactive controls for s'
            'ubmitting information to a web server.") element in the same document. T'
            'his lets you place label elements anywhere within a document, not just a'
            's descendants of their form elements.',
        ),
      ),
      HtmlAttributeData('for',
        description: HtmlMarkupContent(
          'markdown',
          'The [`id`](https://developer.mozilla.org/en-US/docs/Web/HTML/Global_attr'
            'ibutes#attr-id) of a [labelable](https://developer.mozilla.org/en-US/doc'
            's/Web/Guide/HTML/Content_categories#Form_labelable) form-related element'
            ' in the same document as the `<label>` element. The first element in the'
            ' document with an `id` matching the value of the `for` attribute is the '
            '_labeled control_ for this label element, if it is a labelable element. '
            'If it is not labelable then the `for` attribute has no effect. If there '
            'are other elements which also match the `id` value, later in the documen'
            't, they are not considered.\n\n**Note**: A `<label>` element can have bo'
            'th a `for` attribute and a contained control element, as long as the `fo'
            'r` attribute points to the contained control element.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/label'),
    ],
  ),
  HtmlTagData('input',
    isVoid: true,
    description: HtmlMarkupContent(
      'markdown',
      'The input element represents a typed data field, usually with a form con'
        'trol to allow the user to edit the data.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('accept'),
      HtmlAttributeData('alt'),
      HtmlAttributeData('autocomplete',
        valueSet: 'inputautocomplete',
      ),
      HtmlAttributeData('autofocus',
        valueSet: 'v',
      ),
      HtmlAttributeData('checked',
        valueSet: 'v',
      ),
      HtmlAttributeData('dirname'),
      HtmlAttributeData('disabled',
        valueSet: 'v',
      ),
      HtmlAttributeData('form'),
      HtmlAttributeData('formaction'),
      HtmlAttributeData('formenctype',
        valueSet: 'et',
      ),
      HtmlAttributeData('formmethod',
        valueSet: 'fm',
      ),
      HtmlAttributeData('formnovalidate',
        valueSet: 'v',
      ),
      HtmlAttributeData('formtarget'),
      HtmlAttributeData('height'),
      HtmlAttributeData('inputmode',
        valueSet: 'im',
      ),
      HtmlAttributeData('list'),
      HtmlAttributeData('max'),
      HtmlAttributeData('maxlength'),
      HtmlAttributeData('min'),
      HtmlAttributeData('minlength'),
      HtmlAttributeData('multiple',
        valueSet: 'v',
      ),
      HtmlAttributeData('name'),
      HtmlAttributeData('pattern'),
      HtmlAttributeData('placeholder'),
      HtmlAttributeData('readonly',
        valueSet: 'v',
      ),
      HtmlAttributeData('required',
        valueSet: 'v',
      ),
      HtmlAttributeData('size'),
      HtmlAttributeData('src'),
      HtmlAttributeData('step'),
      HtmlAttributeData('type',
        valueSet: 't',
      ),
      HtmlAttributeData('value'),
      HtmlAttributeData('width'),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/input'),
    ],
  ),
  HtmlTagData('button',
    description: HtmlMarkupContent(
      'markdown',
      'The button element represents a button labeled by its contents.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('autofocus',
        description: HtmlMarkupContent(
          'markdown',
          'This Boolean attribute lets you specify that the button should have inpu'
            't focus when the page loads, unless the user overrides it, for example b'
            'y typing in a different control. Only one form-associated element in a d'
            'ocument can have this attribute specified.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('disabled',
        description: HtmlMarkupContent(
          'markdown',
          'This Boolean attribute indicates that the user cannot interact with the '
            'button. If this attribute is not specified, the button inherits its sett'
            'ing from the containing element, for example [`<fieldset>`](https://deve'
            'loper.mozilla.org/en-US/docs/Web/HTML/Element/fieldset "The HTML <fields'
            'et> element is used to group several controls as well as labels (<label>'
            ') within a web form."); if there is no containing element with the **dis'
            'abled** attribute set, then the button is enabled.\n\nFirefox will, unli'
            'ke other browsers, by default, [persist the dynamic disabled state](http'
            's://stackoverflow.com/questions/5985839/bug-with-firefox-disabled-attrib'
            'ute-of-input-not-resetting-when-refreshing) of a [`<button>`](https://de'
            'veloper.mozilla.org/en-US/docs/Web/HTML/Element/button "The HTML <button'
            '> element represents a clickable button, which can be used in forms or a'
            'nywhere in a document that needs simple, standard button functionality."'
            ') across page loads. Use the [`autocomplete`](https://developer.mozilla.'
            'org/en-US/docs/Web/HTML/Element/button#attr-autocomplete) attribute to c'
            'ontrol this feature.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('form',
        description: HtmlMarkupContent(
          'markdown',
          'The form element that the button is associated with (its _form owner_). '
            'The value of the attribute must be the **id** attribute of a [`<form>`]('
            'https://developer.mozilla.org/en-US/docs/Web/HTML/Element/form "The HTML'
            ' <form> element represents a document section that contains interactive '
            'controls for submitting information to a web server.") element in the sa'
            'me document. If this attribute is not specified, the `<button>` element '
            'will be associated to an ancestor [`<form>`](https://developer.mozilla.o'
            'rg/en-US/docs/Web/HTML/Element/form "The HTML <form> element represents '
            'a document section that contains interactive controls for submitting inf'
            'ormation to a web server.") element, if one exists. This attribute enabl'
            'es you to associate `<button>` elements to [`<form>`](https://developer.'
            'mozilla.org/en-US/docs/Web/HTML/Element/form "The HTML <form> element re'
            'presents a document section that contains interactive controls for submi'
            'tting information to a web server.") elements anywhere within a document'
            ', not just as descendants of [`<form>`](https://developer.mozilla.org/en'
            '-US/docs/Web/HTML/Element/form "The HTML <form> element represents a doc'
            'ument section that contains interactive controls for submitting informat'
            'ion to a web server.") elements.',
        ),
      ),
      HtmlAttributeData('formaction',
        description: HtmlMarkupContent(
          'markdown',
          'The URI of a program that processes the information submitted by the but'
            'ton. If specified, it overrides the [`action`](https://developer.mozilla'
            '.org/en-US/docs/Web/HTML/Element/form#attr-action) attribute of the butt'
            'on\'s form owner.',
        ),
      ),
      HtmlAttributeData('formenctype',
        description: HtmlMarkupContent(
          'markdown',
          'If the button is a submit button, this attribute specifies the type of c'
            'ontent that is used to submit the form to the server. Possible values ar'
            'e:\n\n*   `application/x-www-form-urlencoded`: The default value if the '
            'attribute is not specified.\n*   `multipart/form-data`: Use this value i'
            'f you are using an [`<input>`](https://developer.mozilla.org/en-US/docs/'
            'Web/HTML/Element/input "The HTML <input> element is used to create inter'
            'active controls for web-based forms in order to accept data from the use'
            'r; a wide variety of types of input data and control widgets are availab'
            'le, depending on the device and user agent.") element with the [`type`]('
            'https://developer.mozilla.org/en-US/docs/Web/HTML/Element/input#attr-typ'
            'e) attribute set to `file`.\n*   `text/plain`\n\nIf this attribute is sp'
            'ecified, it overrides the [`enctype`](https://developer.mozilla.org/en-U'
            'S/docs/Web/HTML/Element/form#attr-enctype) attribute of the button\'s fo'
            'rm owner.',
        ),
        valueSet: 'et',
      ),
      HtmlAttributeData('formmethod',
        description: HtmlMarkupContent(
          'markdown',
          'If the button is a submit button, this attribute specifies the HTTP meth'
            'od that the browser uses to submit the form. Possible values are:\n\n*  '
            ' `post`: The data from the form are included in the body of the form and'
            ' sent to the server.\n*   `get`: The data from the form are appended to '
            'the **form** attribute URI, with a \'?\' as a separator, and the resulti'
            'ng URI is sent to the server. Use this method when the form has no side-'
            'effects and contains only ASCII characters.\n\nIf specified, this attrib'
            'ute overrides the [`method`](https://developer.mozilla.org/en-US/docs/We'
            'b/HTML/Element/form#attr-method) attribute of the button\'s form owner.',
        ),
        valueSet: 'fm',
      ),
      HtmlAttributeData('formnovalidate',
        description: HtmlMarkupContent(
          'markdown',
          'If the button is a submit button, this Boolean attribute specifies that '
            'the form is not to be validated when it is submitted. If this attribute '
            'is specified, it overrides the [`novalidate`](https://developer.mozilla.'
            'org/en-US/docs/Web/HTML/Element/form#attr-novalidate) attribute of the b'
            'utton\'s form owner.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('formtarget',
        description: HtmlMarkupContent(
          'markdown',
          'If the button is a submit button, this attribute is a name or keyword in'
            'dicating where to display the response that is received after submitting'
            ' the form. This is a name of, or keyword for, a _browsing context_ (for '
            'example, tab, window, or inline frame). If this attribute is specified, '
            'it overrides the [`target`](https://developer.mozilla.org/en-US/docs/Web'
            '/HTML/Element/form#attr-target) attribute of the button\'s form owner. T'
            'he following keywords have special meanings:\n\n*   `_self`: Load the re'
            'sponse into the same browsing context as the current one. This value is '
            'the default if the attribute is not specified.\n*   `_blank`: Load the r'
            'esponse into a new unnamed browsing context.\n*   `_parent`: Load the re'
            'sponse into the parent browsing context of the current one. If there is '
            'no parent, this option behaves the same way as `_self`.\n*   `_top`: Loa'
            'd the response into the top-level browsing context (that is, the browsin'
            'g context that is an ancestor of the current one, and has no parent). If'
            ' there is no parent, this option behaves the same way as `_self`.',
        ),
      ),
      HtmlAttributeData('name',
        description: HtmlMarkupContent(
          'markdown',
          'The name of the button, which is submitted with the form data.',
        ),
      ),
      HtmlAttributeData('type',
        description: HtmlMarkupContent(
          'markdown',
          'The type of the button. Possible values are:\n\n*   `submit`: The button'
            ' submits the form data to the server. This is the default if the attribu'
            'te is not specified, or if the attribute is dynamically changed to an em'
            'pty or invalid value.\n*   `reset`: The button resets all the controls t'
            'o their initial values.\n*   `button`: The button has no default behavio'
            'r. It can have client-side scripts associated with the element\'s events'
            ', which are triggered when the events occur.',
        ),
        valueSet: 'bt',
      ),
      HtmlAttributeData('value',
        description: HtmlMarkupContent(
          'markdown',
          'The initial value of the button. It defines the value associated with th'
            'e button which is submitted with the form data. This value is passed to '
            'the server in params when the form is submitted.',
        ),
      ),
      HtmlAttributeData('autocomplete',
        description: HtmlMarkupContent(
          'markdown',
          'The use of this attribute on a [`<button>`](https://developer.mozilla.or'
            'g/en-US/docs/Web/HTML/Element/button "The HTML <button> element represen'
            'ts a clickable button, which can be used in forms or anywhere in a docum'
            'ent that needs simple, standard button functionality.") is nonstandard a'
            'nd Firefox-specific. By default, unlike other browsers, [Firefox persist'
            's the dynamic disabled state](https://stackoverflow.com/questions/598583'
            '9/bug-with-firefox-disabled-attribute-of-input-not-resetting-when-refres'
            'hing) of a [`<button>`](https://developer.mozilla.org/en-US/docs/Web/HTM'
            'L/Element/button "The HTML <button> element represents a clickable butto'
            'n, which can be used in forms or anywhere in a document that needs simpl'
            'e, standard button functionality.") across page loads. Setting the value'
            ' of this attribute to `off` (i.e. `autocomplete="off"`) disables this fe'
            'ature. See [bug 654072](https://bugzilla.mozilla.org/show_bug.cgi?id=654'
            '072 "if disabled state is changed with javascript, the normal state does'
            'n\'t return after refreshing the page").',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/button'),
    ],
  ),
  HtmlTagData('select',
    description: HtmlMarkupContent(
      'markdown',
      'The select element represents a control for selecting amongst a set of o'
        'ptions.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('autocomplete',
        description: HtmlMarkupContent(
          'markdown',
          'A [`DOMString`](https://developer.mozilla.org/en-US/docs/Web/API/DOMStri'
            'ng "DOMString is a UTF-16 String. As JavaScript already uses such string'
            's, DOMString is mapped directly to a String.") providing a hint for a [u'
            'ser agent\'s](https://developer.mozilla.org/en-US/docs/Glossary/user_age'
            'nt "user agent\'s: A user agent is a computer program representing a per'
            'son, for example, a browser in a Web context.") autocomplete feature. Se'
            'e [The HTML autocomplete attribute](https://developer.mozilla.org/en-US/'
            'docs/Web/HTML/Attributes/autocomplete) for a complete list of values and'
            ' details on how to use autocomplete.',
        ),
        valueSet: 'inputautocomplete',
      ),
      HtmlAttributeData('autofocus',
        description: HtmlMarkupContent(
          'markdown',
          'This Boolean attribute lets you specify that a form control should have '
            'input focus when the page loads. Only one form element in a document can'
            ' have the `autofocus` attribute.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('disabled',
        description: HtmlMarkupContent(
          'markdown',
          'This Boolean attribute indicates that the user cannot interact with the '
            'control. If this attribute is not specified, the control inherits its se'
            'tting from the containing element, for example `fieldset`; if there is n'
            'o containing element with the `disabled` attribute set, then the control'
            ' is enabled.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('form',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute lets you specify the form element to which the select ele'
            'ment is associated (that is, its "form owner"). If this attribute is spe'
            'cified, its value must be the same as the `id` of a form element in the '
            'same document. This enables you to place select elements anywhere within'
            ' a document, not just as descendants of their form elements.',
        ),
      ),
      HtmlAttributeData('multiple',
        description: HtmlMarkupContent(
          'markdown',
          'This Boolean attribute indicates that multiple options can be selected i'
            'n the list. If it is not specified, then only one option can be selected'
            ' at a time. When `multiple` is specified, most browsers will show a scro'
            'lling list box instead of a single line dropdown.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('name',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute is used to specify the name of the control.',
        ),
      ),
      HtmlAttributeData('required',
        description: HtmlMarkupContent(
          'markdown',
          'A Boolean attribute indicating that an option with a non-empty string va'
            'lue must be selected.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('size',
        description: HtmlMarkupContent(
          'markdown',
          'If the control is presented as a scrolling list box (e.g. when `multiple'
            '` is specified), this attribute represents the number of rows in the lis'
            't that should be visible at one time. Browsers are not required to prese'
            'nt a select element as a scrolled list box. The default value is 0.\n\n*'
            '*Note:** According to the HTML5 specification, the default value for siz'
            'e should be 1; however, in practice, this has been found to break some w'
            'eb sites, and no other browser currently does that, so Mozilla has opted'
            ' to continue to return 0 for the time being with Firefox.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/select'),
    ],
  ),
  HtmlTagData('datalist',
    description: HtmlMarkupContent(
      'markdown',
      'The datalist element represents a set of option elements that represent '
        'predefined options for other controls. In the rendering, the datalist el'
        'ement represents nothing and it, along with its children, should be hidd'
        'en.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/datalist'),
    ],
  ),
  HtmlTagData('optgroup',
    description: HtmlMarkupContent(
      'markdown',
      'The optgroup element represents a group of option elements with a common'
        ' label.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('disabled',
        description: HtmlMarkupContent(
          'markdown',
          'If this Boolean attribute is set, none of the items in this option group'
            ' is selectable. Often browsers grey out such control and it won\'t recei'
            've any browsing events, like mouse clicks or focus-related ones.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('label',
        description: HtmlMarkupContent(
          'markdown',
          'The name of the group of options, which the browser can use when labelin'
            'g the options in the user interface. This attribute is mandatory if this'
            ' element is used.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/optgroup'),
    ],
  ),
  HtmlTagData('option',
    description: HtmlMarkupContent(
      'markdown',
      'The option element represents an option in a select element or as part o'
        'f a list of suggestions in a datalist element.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('disabled',
        description: HtmlMarkupContent(
          'markdown',
          'If this Boolean attribute is set, this option is not checkable. Often br'
            'owsers grey out such control and it won\'t receive any browsing event, l'
            'ike mouse clicks or focus-related ones. If this attribute is not set, th'
            'e element can still be disabled if one of its ancestors is a disabled [`'
            '<optgroup>`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/o'
            'ptgroup "The HTML <optgroup> element creates a grouping of options withi'
            'n a <select> element.") element.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('label',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute is text for the label indicating the meaning of the optio'
            'n. If the `label` attribute isn\'t defined, its value is that of the ele'
            'ment text content.',
        ),
      ),
      HtmlAttributeData('selected',
        description: HtmlMarkupContent(
          'markdown',
          'If present, this Boolean attribute indicates that the option is initiall'
            'y selected. If the `<option>` element is the descendant of a [`<select>`'
            '](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/select "The '
            'HTML <select> element represents a control that provides a menu of optio'
            'ns") element whose [`multiple`](https://developer.mozilla.org/en-US/docs'
            '/Web/HTML/Element/select#attr-multiple) attribute is not set, only one s'
            'ingle `<option>` of this [`<select>`](https://developer.mozilla.org/en-U'
            'S/docs/Web/HTML/Element/select "The HTML <select> element represents a c'
            'ontrol that provides a menu of options") element may have the `selected`'
            ' attribute.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('value',
        description: HtmlMarkupContent(
          'markdown',
          'The content of this attribute represents the value to be submitted with '
            'the form, should this option be selected. If this attribute is omitted, '
            'the value is taken from the text content of the option element.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/option'),
    ],
  ),
  HtmlTagData('textarea',
    description: HtmlMarkupContent(
      'markdown',
      'The textarea element represents a multiline plain text edit control for '
        'the element\'s raw value. The contents of the control represent the cont'
        'rol\'s default value.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('autocomplete',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute indicates whether the value of the control can be automat'
            'ically completed by the browser. Possible values are:\n\n*   `off`: The '
            'user must explicitly enter a value into this field for every use, or the'
            ' document provides its own auto-completion method; the browser does not '
            'automatically complete the entry.\n*   `on`: The browser can automatical'
            'ly complete the value based on values that the user has entered during p'
            'revious uses.\n\nIf the `autocomplete` attribute is not specified on a `'
            '<textarea>` element, then the browser uses the `autocomplete` attribute '
            'value of the `<textarea>` element\'s form owner. The form owner is eithe'
            'r the [`<form>`](https://developer.mozilla.org/en-US/docs/Web/HTML/Eleme'
            'nt/form "The HTML <form> element represents a document section that cont'
            'ains interactive controls for submitting information to a web server.") '
            'element that this `<textarea>` element is a descendant of or the form el'
            'ement whose `id` is specified by the `form` attribute of the input eleme'
            'nt. For more information, see the [`autocomplete`](https://developer.moz'
            'illa.org/en-US/docs/Web/HTML/Element/form#attr-autocomplete) attribute i'
            'n [`<form>`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/f'
            'orm "The HTML <form> element represents a document section that contains'
            ' interactive controls for submitting information to a web server.").',
        ),
        valueSet: 'inputautocomplete',
      ),
      HtmlAttributeData('autofocus',
        description: HtmlMarkupContent(
          'markdown',
          'This Boolean attribute lets you specify that a form control should have '
            'input focus when the page loads. Only one form-associated element in a d'
            'ocument can have this attribute specified.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('cols',
        description: HtmlMarkupContent(
          'markdown',
          'The visible width of the text control, in average character widths. If i'
            't is specified, it must be a positive integer. If it is not specified, t'
            'he default value is `20`.',
        ),
      ),
      HtmlAttributeData('dirname'),
      HtmlAttributeData('disabled',
        description: HtmlMarkupContent(
          'markdown',
          'This Boolean attribute indicates that the user cannot interact with the '
            'control. If this attribute is not specified, the control inherits its se'
            'tting from the containing element, for example [`<fieldset>`](https://de'
            'veloper.mozilla.org/en-US/docs/Web/HTML/Element/fieldset "The HTML <fiel'
            'dset> element is used to group several controls as well as labels (<labe'
            'l>) within a web form."); if there is no containing element when the `di'
            'sabled` attribute is set, the control is enabled.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('form',
        description: HtmlMarkupContent(
          'markdown',
          'The form element that the `<textarea>` element is associated with (its "'
            'form owner"). The value of the attribute must be the `id` of a form elem'
            'ent in the same document. If this attribute is not specified, the `<text'
            'area>` element must be a descendant of a form element. This attribute en'
            'ables you to place `<textarea>` elements anywhere within a document, not'
            ' just as descendants of form elements.',
        ),
      ),
      HtmlAttributeData('inputmode',
        valueSet: 'im',
      ),
      HtmlAttributeData('maxlength',
        description: HtmlMarkupContent(
          'markdown',
          'The maximum number of characters (unicode code points) that the user can'
            ' enter. If this value isn\'t specified, the user can enter an unlimited '
            'number of characters.',
        ),
      ),
      HtmlAttributeData('minlength',
        description: HtmlMarkupContent(
          'markdown',
          'The minimum number of characters (unicode code points) required that the'
            ' user should enter.',
        ),
      ),
      HtmlAttributeData('name',
        description: HtmlMarkupContent(
          'markdown',
          'The name of the control.',
        ),
      ),
      HtmlAttributeData('placeholder',
        description: HtmlMarkupContent(
          'markdown',
          'A hint to the user of what can be entered in the control. Carriage retur'
            'ns or line-feeds within the placeholder text must be treated as line bre'
            'aks when rendering the hint.\n\n**Note:** Placeholders should only be us'
            'ed to show an example of the type of data that should be entered into a '
            'form; they are _not_ a substitute for a proper [`<label>`](https://devel'
            'oper.mozilla.org/en-US/docs/Web/HTML/Element/label "The HTML <label> ele'
            'ment represents a caption for an item in a user interface.") element tie'
            'd to the input. See [Labels and placeholders](https://developer.mozilla.'
            'org/en-US/docs/Web/HTML/Element/input#Labels_and_placeholders "The HTML '
            '<input> element is used to create interactive controls for web-based for'
            'ms in order to accept data from the user; a wide variety of types of inp'
            'ut data and control widgets are available, depending on the device and u'
            'ser agent.") in [<input>: The Input (Form Input) element](https://develo'
            'per.mozilla.org/en-US/docs/Web/HTML/Element/input "The HTML <input> elem'
            'ent is used to create interactive controls for web-based forms in order '
            'to accept data from the user; a wide variety of types of input data and '
            'control widgets are available, depending on the device and user agent.")'
            ' for a full explanation.',
        ),
      ),
      HtmlAttributeData('readonly',
        description: HtmlMarkupContent(
          'markdown',
          'This Boolean attribute indicates that the user cannot modify the value o'
            'f the control. Unlike the `disabled` attribute, the `readonly` attribute'
            ' does not prevent the user from clicking or selecting in the control. Th'
            'e value of a read-only control is still submitted with the form.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('required',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute specifies that the user must fill in a value before submi'
            'tting a form.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('rows',
        description: HtmlMarkupContent(
          'markdown',
          'The number of visible text lines for the control.',
        ),
      ),
      HtmlAttributeData('wrap',
        description: HtmlMarkupContent(
          'markdown',
          'Indicates how the control wraps text. Possible values are:\n\n*   `hard`'
            ': The browser automatically inserts line breaks (CR+LF) so that each lin'
            'e has no more than the width of the control; the `cols` attribute must a'
            'lso be specified for this to take effect.\n*   `soft`: The browser ensur'
            'es that all line breaks in the value consist of a CR+LF pair, but does n'
            'ot insert any additional line breaks.\n*   `off` : Like `soft` but chang'
            'es appearance to `white-space: pre` so line segments exceeding `cols` ar'
            'e not wrapped and the `<textarea>` becomes horizontally scrollable.\n\nI'
            'f this attribute is not specified, `soft` is its default value.',
        ),
        valueSet: 'w',
      ),
      HtmlAttributeData('autocapitalize',
        description: HtmlMarkupContent(
          'markdown',
          'This is a non-standard attribute supported by WebKit on iOS (therefore n'
            'early all browsers running on iOS, including Safari, Firefox, and Chrome'
            '), which controls whether and how the text value should be automatically'
            ' capitalized as it is entered/edited by the user. The non-deprecated val'
            'ues are available in iOS 5 and later. Possible values are:\n\n*   `none`'
            ': Completely disables automatic capitalization.\n*   `sentences`: Automa'
            'tically capitalize the first letter of sentences.\n*   `words`: Automati'
            'cally capitalize the first letter of words.\n*   `characters`: Automatic'
            'ally capitalize all characters.\n*   `on`: Deprecated since iOS 5.\n*   '
            '`off`: Deprecated since iOS 5.',
        ),
      ),
      HtmlAttributeData('spellcheck',
        description: HtmlMarkupContent(
          'markdown',
          'Specifies whether the `<textarea>` is subject to spell checking by the u'
            'nderlying browser/OS. the value can be:\n\n*   `true`: Indicates that th'
            'e element needs to have its spelling and grammar checked.\n*   `default`'
            ' : Indicates that the element is to act according to a default behavior,'
            ' possibly based on the parent element\'s own `spellcheck` value.\n*   `f'
            'alse` : Indicates that the element should not be spell checked.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/textarea'),
    ],
  ),
  HtmlTagData('output',
    description: HtmlMarkupContent(
      'markdown',
      'The output element represents the result of a calculation performed by t'
        'he application, or the result of a user action.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('for',
        description: HtmlMarkupContent(
          'markdown',
          'A space-separated list of other elements’ [`id`](https://developer.mozil'
            'la.org/en-US/docs/Web/HTML/Global_attributes/id)s, indicating that those'
            ' elements contributed input values to (or otherwise affected) the calcul'
            'ation.',
        ),
      ),
      HtmlAttributeData('form',
        description: HtmlMarkupContent(
          'markdown',
          'The [form element](https://developer.mozilla.org/en-US/docs/Web/HTML/Ele'
            'ment/form) that this element is associated with (its "form owner"). The '
            'value of the attribute must be an `id` of a form element in the same doc'
            'ument. If this attribute is not specified, the output element must be a '
            'descendant of a form element. This attribute enables you to place output'
            ' elements anywhere within a document, not just as descendants of their f'
            'orm elements.',
        ),
      ),
      HtmlAttributeData('name',
        description: HtmlMarkupContent(
          'markdown',
          'The name of the element, exposed in the [`HTMLFormElement`](https://deve'
            'loper.mozilla.org/en-US/docs/Web/API/HTMLFormElement "The HTMLFormElemen'
            't interface represents a <form> element in the DOM; it allows access to '
            'and in some cases modification of aspects of the form, as well as access'
            ' to its component elements.") API.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/output'),
    ],
  ),
  HtmlTagData('progress',
    description: HtmlMarkupContent(
      'markdown',
      'The progress element represents the completion progress of a task. The p'
        'rogress is either indeterminate, indicating that progress is being made '
        'but that it is not clear how much more work remains to be done before th'
        'e task is complete (e.g. because the task is waiting for a remote host t'
        'o respond), or the progress is a number in the range zero to a maximum, '
        'giving the fraction of work that has so far been completed.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('value',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute specifies how much of the task that has been completed. I'
            't must be a valid floating point number between 0 and `max`, or between '
            '0 and 1 if `max` is omitted. If there is no `value` attribute, the progr'
            'ess bar is indeterminate; this indicates that an activity is ongoing wit'
            'h no indication of how long it is expected to take.',
        ),
      ),
      HtmlAttributeData('max',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute describes how much work the task indicated by the `progre'
            'ss` element requires. The `max` attribute, if present, must have a value'
            ' greater than zero and be a valid floating point number. The default val'
            'ue is 1.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/progress'),
    ],
  ),
  HtmlTagData('meter',
    description: HtmlMarkupContent(
      'markdown',
      'The meter element represents a scalar measurement within a known range, '
        'or a fractional value; for example disk usage, the relevance of a query '
        'result, or the fraction of a voting population to have selected a partic'
        'ular candidate.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('value',
        description: HtmlMarkupContent(
          'markdown',
          'The current numeric value. This must be between the minimum and maximum '
            'values (`min` attribute and `max` attribute) if they are specified. If u'
            'nspecified or malformed, the value is 0. If specified, but not within th'
            'e range given by the `min` attribute and `max` attribute, the value is e'
            'qual to the nearest end of the range.\n\n**Usage note:** Unless the `val'
            'ue` attribute is between `0` and `1` (inclusive), the `min` and `max` at'
            'tributes should define the range so that the `value` attribute\'s value '
            'is within it.',
        ),
      ),
      HtmlAttributeData('min',
        description: HtmlMarkupContent(
          'markdown',
          'The lower numeric bound of the measured range. This must be less than th'
            'e maximum value (`max` attribute), if specified. If unspecified, the min'
            'imum value is 0.',
        ),
      ),
      HtmlAttributeData('max',
        description: HtmlMarkupContent(
          'markdown',
          'The upper numeric bound of the measured range. This must be greater than'
            ' the minimum value (`min` attribute), if specified. If unspecified, the '
            'maximum value is 1.',
        ),
      ),
      HtmlAttributeData('low',
        description: HtmlMarkupContent(
          'markdown',
          'The upper numeric bound of the low end of the measured range. This must '
            'be greater than the minimum value (`min` attribute), and it also must be'
            ' less than the high value and maximum value (`high` attribute and `max` '
            'attribute, respectively), if any are specified. If unspecified, or if le'
            'ss than the minimum value, the `low` value is equal to the minimum value'
            '.',
        ),
      ),
      HtmlAttributeData('high',
        description: HtmlMarkupContent(
          'markdown',
          'The lower numeric bound of the high end of the measured range. This must'
            ' be less than the maximum value (`max` attribute), and it also must be g'
            'reater than the low value and minimum value (`low` attribute and **min**'
            ' attribute, respectively), if any are specified. If unspecified, or if g'
            'reater than the maximum value, the `high` value is equal to the maximum '
            'value.',
        ),
      ),
      HtmlAttributeData('optimum',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute indicates the optimal numeric value. It must be within th'
            'e range (as defined by the `min` attribute and `max` attribute). When us'
            'ed with the `low` attribute and `high` attribute, it gives an indication'
            ' where along the range is considered preferable. For example, if it is b'
            'etween the `min` attribute and the `low` attribute, then the lower range'
            ' is considered preferred.',
        ),
      ),
      HtmlAttributeData('form',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute associates the element with a `form` element that has own'
            'ership of the `meter` element. For example, a `meter` might be displayin'
            'g a range corresponding to an `input` element of `type` _number_. This a'
            'ttribute is only used if the `meter` element is being used as a form-ass'
            'ociated element; even then, it may be omitted if the element appears as '
            'a descendant of a `form` element.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/meter'),
    ],
  ),
  HtmlTagData('fieldset',
    description: HtmlMarkupContent(
      'markdown',
      'The fieldset element represents a set of form controls optionally groupe'
        'd under a common name.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('disabled',
        description: HtmlMarkupContent(
          'markdown',
          'If this Boolean attribute is set, all form controls that are descendants'
            ' of the `<fieldset>`, are disabled, meaning they are not editable and wo'
            'n\'t be submitted along with the `<form>`. They won\'t receive any brows'
            'ing events, like mouse clicks or focus-related events. By default browse'
            'rs display such controls grayed out. Note that form elements inside the '
            '[`<legend>`](https://developer.mozilla.org/en-US/docs/Web/HTML/Element/l'
            'egend "The HTML <legend> element represents a caption for the content of'
            ' its parent <fieldset>.") element won\'t be disabled.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('form',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute takes the value of the `id` attribute of a [`<form>`](htt'
            'ps://developer.mozilla.org/en-US/docs/Web/HTML/Element/form "The HTML <f'
            'orm> element represents a document section that contains interactive con'
            'trols for submitting information to a web server.") element you want the'
            ' `<fieldset>` to be part of, even if it is not inside the form.',
        ),
      ),
      HtmlAttributeData('name',
        description: HtmlMarkupContent(
          'markdown',
          'The name associated with the group.\n\n**Note**: The caption for the fie'
            'ldset is given by the first [`<legend>`](https://developer.mozilla.org/e'
            'n-US/docs/Web/HTML/Element/legend "The HTML <legend> element represents '
            'a caption for the content of its parent <fieldset>.") element nested ins'
            'ide it.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/fieldset'),
    ],
  ),
  HtmlTagData('legend',
    description: HtmlMarkupContent(
      'markdown',
      'The legend element represents a caption for the rest of the contents of '
        'the legend element\'s parent fieldset element, if any.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/legend'),
    ],
  ),
  HtmlTagData('details',
    description: HtmlMarkupContent(
      'markdown',
      'The details element represents a disclosure widget from which the user c'
        'an obtain additional information or controls.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('open',
        description: HtmlMarkupContent(
          'markdown',
          'This Boolean attribute indicates whether or not the details — that is, t'
            'he contents of the `<details>` element — are currently visible. The defa'
            'ult, `false`, means the details are not visible.',
        ),
        valueSet: 'v',
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/details'),
    ],
  ),
  HtmlTagData('summary',
    description: HtmlMarkupContent(
      'markdown',
      'The summary element represents a summary, caption, or legend for the res'
        't of the contents of the summary element\'s parent details element, if a'
        'ny.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/summary'),
    ],
  ),
  HtmlTagData('dialog',
    description: HtmlMarkupContent(
      'markdown',
      'The dialog element represents a part of an application that a user inter'
        'acts with to perform a task, for example a dialog box, inspector, or win'
        'dow.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('open',
        description: HtmlMarkupContent(
          'markdown',
          'Indicates that the dialog is active and available for interaction. When '
            'the `open` attribute is not set, the dialog shouldn\'t be shown to the u'
            'ser.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/dialog'),
    ],
  ),
  HtmlTagData('script',
    description: HtmlMarkupContent(
      'markdown',
      'The script element allows authors to include dynamic script and data blo'
        'cks in their documents. The element does not represent content for the u'
        'ser.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('src',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute specifies the URI of an external script; this can be used'
            ' as an alternative to embedding a script directly within a document.\n\n'
            'If a `script` element has a `src` attribute specified, it should not hav'
            'e a script embedded inside its tags.',
        ),
      ),
      HtmlAttributeData('type',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute indicates the type of script represented. The value of th'
            'is attribute will be in one of the following categories:\n\n*   **Omitte'
            'd or a JavaScript MIME type:** For HTML5-compliant browsers this indicat'
            'es the script is JavaScript. HTML5 specification urges authors to omit t'
            'he attribute rather than provide a redundant MIME type. In earlier brows'
            'ers, this identified the scripting language of the embedded or imported '
            '(via the `src` attribute) code. JavaScript MIME types are [listed in the'
            ' specification](https://developer.mozilla.org/en-US/docs/Web/HTTP/Basics'
            '_of_HTTP/MIME_types#JavaScript_types).\n*   **`module`:** For HTML5-comp'
            'liant browsers the code is treated as a JavaScript module. The processin'
            'g of the script contents is not affected by the `charset` and `defer` at'
            'tributes. For information on using `module`, see [ES6 in Depth: Modules]'
            '(https://hacks.mozilla.org/2015/08/es6-in-depth-modules/). Code may beha'
            've differently when the `module` keyword is used.\n*   **Any other value'
            ':** The embedded content is treated as a data block which won\'t be proc'
            'essed by the browser. Developers must use a valid MIME type that is not '
            'a JavaScript MIME type to denote data blocks. The `src` attribute will b'
            'e ignored.\n\n**Note:** in Firefox you could specify the version of Java'
            'Script contained in a `<script>` element by including a non-standard `ve'
            'rsion` parameter inside the `type` attribute — for example `type="text/j'
            'avascript;version=1.8"`. This has been removed in Firefox 59 (see [bug 1'
            '428745](https://bugzilla.mozilla.org/show_bug.cgi?id=1428745 "FIXED: Rem'
            'ove support for version parameter from script loader")).',
        ),
      ),
      HtmlAttributeData('charset'),
      HtmlAttributeData('async',
        description: HtmlMarkupContent(
          'markdown',
          'This is a Boolean attribute indicating that the browser should, if possi'
            'ble, load the script asynchronously.\n\nThis attribute must not be used '
            'if the `src` attribute is absent (i.e. for inline scripts). If it is inc'
            'luded in this case it will have no effect.\n\nBrowsers usually assume th'
            'e worst case scenario and load scripts synchronously, (i.e. `async="fals'
            'e"`) during HTML parsing.\n\nDynamically inserted scripts (using [`docum'
            'ent.createElement()`](https://developer.mozilla.org/en-US/docs/Web/API/D'
            'ocument/createElement "In an HTML document, the document.createElement()'
            ' method creates the HTML element specified by tagName, or an HTMLUnknown'
            'Element if tagName isn\'t recognized.")) load asynchronously by default,'
            ' so to turn on synchronous loading (i.e. scripts load in the order they '
            'were inserted) set `async="false"`.\n\nSee [Browser compatibility](#Brow'
            'ser_compatibility) for notes on browser support. See also [Async scripts'
            ' for asm.js](https://developer.mozilla.org/en-US/docs/Games/Techniques/A'
            'sync_scripts).',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('defer',
        description: HtmlMarkupContent(
          'markdown',
          'This Boolean attribute is set to indicate to a browser that the script i'
            's meant to be executed after the document has been parsed, but before fi'
            'ring [`DOMContentLoaded`](https://developer.mozilla.org/en-US/docs/Web/E'
            'vents/DOMContentLoaded "/en-US/docs/Web/Events/DOMContentLoaded").\n\nSc'
            'ripts with the `defer` attribute will prevent the `DOMContentLoaded` eve'
            'nt from firing until the script has loaded and finished evaluating.\n\nT'
            'his attribute must not be used if the `src` attribute is absent (i.e. fo'
            'r inline scripts), in this case it would have no effect.\n\nTo achieve a'
            ' similar effect for dynamically inserted scripts use `async="false"` ins'
            'tead. Scripts with the `defer` attribute will execute in the order in wh'
            'ich they appear in the document.',
        ),
        valueSet: 'v',
      ),
      HtmlAttributeData('crossorigin',
        description: HtmlMarkupContent(
          'markdown',
          'Normal `script` elements pass minimal information to the [`window.onerro'
            'r`](https://developer.mozilla.org/en-US/docs/Web/API/GlobalEventHandlers'
            '/onerror "The onerror property of the GlobalEventHandlers mixin is an Ev'
            'entHandler that processes error events.") for scripts which do not pass '
            'the standard [CORS](https://developer.mozilla.org/en-US/docs/Glossary/CO'
            'RS "CORS: CORS (Cross-Origin Resource Sharing) is a system, consisting o'
            'f transmitting HTTP headers, that determines whether browsers block fron'
            'tend JavaScript code from accessing responses for cross-origin requests.'
            '") checks. To allow error logging for sites which use a separate domain '
            'for static media, use this attribute. See [CORS settings attributes](htt'
            'ps://developer.mozilla.org/en-US/docs/Web/HTML/CORS_settings_attributes)'
            ' for a more descriptive explanation of its valid arguments.',
        ),
        valueSet: 'xo',
      ),
      HtmlAttributeData('nonce',
        description: HtmlMarkupContent(
          'markdown',
          'A cryptographic nonce (number used once) to list the allowed inline scri'
            'pts in a [script-src Content-Security-Policy](https://developer.mozilla.'
            'org/en-US/docs/Web/HTTP/Headers/Content-Security-Policy/script-src). The'
            ' server must generate a unique nonce value each time it transmits a poli'
            'cy. It is critical to provide a nonce that cannot be guessed as bypassin'
            'g a resource\'s policy is otherwise trivial.',
        ),
      ),
      HtmlAttributeData('integrity',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute contains inline metadata that a user agent can use to ver'
            'ify that a fetched resource has been delivered free of unexpected manipu'
            'lation. See [Subresource Integrity](https://developer.mozilla.org/en-US/'
            'docs/Web/Security/Subresource_Integrity).',
        ),
      ),
      HtmlAttributeData('nomodule',
        description: HtmlMarkupContent(
          'markdown',
          'This Boolean attribute is set to indicate that the script should not be '
            'executed in browsers that support [ES2015 modules](https://hacks.mozilla'
            '.org/2015/08/es6-in-depth-modules/) — in effect, this can be used to ser'
            've fallback scripts to older browsers that do not support modular JavaSc'
            'ript code.',
        ),
      ),
      HtmlAttributeData('referrerpolicy',
        description: HtmlMarkupContent(
          'markdown',
          'Indicates which [referrer](https://developer.mozilla.org/en-US/docs/Web/'
            'API/Document/referrer) to send when fetching the script, or resources fe'
            'tched by the script:\n\n*   `no-referrer`: The [`Referer`](https://devel'
            'oper.mozilla.org/en-US/docs/Web/HTTP/Headers/Referer "The Referer reques'
            't header contains the address of the previous web page from which a link'
            ' to the currently requested page was followed. The Referer header allows'
            ' servers to identify where people are visiting them from and may use tha'
            't data for analytics, logging, or optimized caching, for example.") head'
            'er will not be sent.\n*   `no-referrer-when-downgrade` (default): The [`'
            'Referer`](https://developer.mozilla.org/en-US/docs/Web/HTTP/Headers/Refe'
            'rer "The Referer request header contains the address of the previous web'
            ' page from which a link to the currently requested page was followed. Th'
            'e Referer header allows servers to identify where people are visiting th'
            'em from and may use that data for analytics, logging, or optimized cachi'
            'ng, for example.") header will not be sent to [origin](https://developer'
            '.mozilla.org/en-US/docs/Glossary/origin "origin: Web content\'s origin i'
            's defined by the scheme (protocol), host (domain), and port of the URL u'
            'sed to access it. Two objects have the same origin only when the scheme,'
            ' host, and port all match.")s without [TLS](https://developer.mozilla.or'
            'g/en-US/docs/Glossary/TLS "TLS: Transport Layer Security (TLS), previous'
            'ly known as Secure Sockets Layer (SSL), is a protocol used by applicatio'
            'ns to communicate securely across a network, preventing tampering with a'
            'nd eavesdropping on email, web browsing, messaging, and other protocols.'
            '") ([HTTPS](https://developer.mozilla.org/en-US/docs/Glossary/HTTPS "HTT'
            'PS: HTTPS (HTTP Secure) is an encrypted version of the HTTP protocol. It'
            ' usually uses SSL or TLS to encrypt all communication between a client a'
            'nd a server. This secure connection allows clients to safely exchange se'
            'nsitive data with a server, for example for banking activities or online'
            ' shopping.")).\n*   `origin`: The sent referrer will be limited to the o'
            'rigin of the referring page: its [scheme](https://developer.mozilla.org/'
            'en-US/docs/Archive/Mozilla/URIScheme), [host](https://developer.mozilla.'
            'org/en-US/docs/Glossary/host "host: A host is a device connected to the '
            'Internet (or a local network). Some hosts called servers offer additiona'
            'l services like serving webpages or storing files and emails."), and [po'
            'rt](https://developer.mozilla.org/en-US/docs/Glossary/port "port: For a '
            'computer connected to a network with an IP address, a port is a communic'
            'ation endpoint. Ports are designated by numbers, and below 1024 each por'
            't is associated by default with a specific protocol.").\n*   `origin-whe'
            'n-cross-origin`: The referrer sent to other origins will be limited to t'
            'he scheme, the host, and the port. Navigations on the same origin will s'
            'till include the path.\n*   `same-origin`: A referrer will be sent for ['
            'same origin](https://developer.mozilla.org/en-US/docs/Glossary/Same-orig'
            'in_policy "same origin: The same-origin policy is a critical security me'
            'chanism that restricts how a document or script loaded from one origin c'
            'an interact with a resource from another origin."), but cross-origin req'
            'uests will contain no referrer information.\n*   `strict-origin`: Only s'
            'end the origin of the document as the referrer when the protocol securit'
            'y level stays the same (e.g. HTTPS→HTTPS), but don\'t send it to a less '
            'secure destination (e.g. HTTPS→HTTP).\n*   `strict-origin-when-cross-ori'
            'gin`: Send a full URL when performing a same-origin request, but only se'
            'nd the origin when the protocol security level stays the same (e.g.HTTPS'
            '→HTTPS), and send no header to a less secure destination (e.g. HTTPS→HTT'
            'P).\n*   `unsafe-url`: The referrer will include the origin _and_ the pa'
            'th (but not the [fragment](https://developer.mozilla.org/en-US/docs/Web/'
            'API/HTMLHyperlinkElementUtils/hash), [password](https://developer.mozill'
            'a.org/en-US/docs/Web/API/HTMLHyperlinkElementUtils/password), or [userna'
            'me](https://developer.mozilla.org/en-US/docs/Web/API/HTMLHyperlinkElemen'
            'tUtils/username)). **This value is unsafe**, because it leaks origins an'
            'd paths from TLS-protected resources to insecure origins.\n\n**Note**: A'
            'n empty string value (`""`) is both the default value, and a fallback va'
            'lue if `referrerpolicy` is not supported. If `referrerpolicy` is not exp'
            'licitly specified on the `<script>` element, it will adopt a higher-leve'
            'l referrer policy, i.e. one set on the whole document or domain. If a hi'
            'gher-level policy is not available, the empty string is treated as being'
            ' equivalent to `no-referrer-when-downgrade`.',
        ),
      ),
      HtmlAttributeData('text',
        description: HtmlMarkupContent(
          'markdown',
          'Like the `textContent` attribute, this attribute sets the text content o'
            'f the element. Unlike the `textContent` attribute, however, this attribu'
            'te is evaluated as executable code after the node is inserted into the D'
            'OM.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/script'),
    ],
  ),
  HtmlTagData('noscript',
    description: HtmlMarkupContent(
      'markdown',
      'The noscript element represents nothing if scripting is enabled, and rep'
        'resents its children if scripting is disabled. It is used to present dif'
        'ferent markup to user agents that support scripting and those that don\''
        't support scripting, by affecting how the document is parsed.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/noscript'),
    ],
  ),
  HtmlTagData('template',
    description: HtmlMarkupContent(
      'markdown',
      'The template element is used to declare fragments of HTML that can be cl'
        'oned and inserted in the document by script.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/template'),
    ],
  ),
  HtmlTagData('canvas',
    description: HtmlMarkupContent(
      'markdown',
      'The canvas element provides scripts with a resolution-dependent bitmap c'
        'anvas, which can be used for rendering graphs, game graphics, art, or ot'
        'her visual images on the fly.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('width',
        description: HtmlMarkupContent(
          'markdown',
          'The width of the coordinate space in CSS pixels. Defaults to 300.',
        ),
      ),
      HtmlAttributeData('height',
        description: HtmlMarkupContent(
          'markdown',
          'The height of the coordinate space in CSS pixels. Defaults to 150.',
        ),
      ),
      HtmlAttributeData('moz-opaque',
        description: HtmlMarkupContent(
          'markdown',
          'Lets the canvas know whether or not translucency will be a factor. If th'
            'e canvas knows there\'s no translucency, painting performance can be opt'
            'imized. This is only supported by Mozilla-based browsers; use the standa'
            'rdized [`canvas.getContext(\'2d\', { alpha: false })`](https://developer'
            '.mozilla.org/en-US/docs/Web/API/HTMLCanvasElement/getContext "The HTMLCa'
            'nvasElement.getContext() method returns a drawing context on the canvas,'
            ' or null if the context identifier is not supported.") instead.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/canvas'),
    ],
  ),
  HtmlTagData('slot',
    description: HtmlMarkupContent(
      'markdown',
      'The slot element is a placeholder inside a web component that you can fi'
        'll with your own markup, which lets you create separate DOM trees and pr'
        'esent them together.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('name',
        description: HtmlMarkupContent(
          'markdown',
          'The slot\'s name.\nA **named slot** is a `<slot>` element with a `name` '
            'attribute.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/slot'),
    ],
  ),
  HtmlTagData('data',
    description: HtmlMarkupContent(
      'markdown',
      'The data element links a given piece of content with a machine-readable '
        'translation.',
    ),
    attributes: <HtmlAttributeData>[
      HtmlAttributeData('value',
        description: HtmlMarkupContent(
          'markdown',
          'This attribute specifies the machine-readable translation of the content'
            ' of the element.',
        ),
      ),
    ],
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/data'),
    ],
  ),
  HtmlTagData('hgroup',
    description: HtmlMarkupContent(
      'markdown',
      'The hgroup element represents a heading and related content. It groups a'
        ' single h1–h6 element with one or more p.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/hgroup'),
    ],
  ),
  HtmlTagData('menu',
    description: HtmlMarkupContent(
      'markdown',
      'The menu element represents an unordered list of interactive items.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Element/menu'),
    ],
  ),
];

/// Default provider global attributes (provided after each tag's own
/// attributes, like `HTMLDataProvider.provideAttributes`).
const List<HtmlAttributeData> htmlGlobalAttributes = <HtmlAttributeData>[
  HtmlAttributeData('accesskey',
    description: HtmlMarkupContent(
      'markdown',
      'Provides a hint for generating a keyboard shortcut for the current eleme'
        'nt. This attribute consists of a space-separated list of characters. The'
        ' browser should use the first one that exists on the computer keyboard l'
        'ayout.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/accesskey'),
    ],
  ),
  HtmlAttributeData('autocapitalize',
    description: HtmlMarkupContent(
      'markdown',
      'Controls whether and how text input is automatically capitalized as it i'
        's entered/edited by the user. It can have the following values:\n\n*   `'
        'off` or `none`, no autocapitalization is applied (all letters default to'
        ' lowercase)\n*   `on` or `sentences`, the first letter of each sentence '
        'defaults to a capital letter; all other letters default to lowercase\n* '
        '  `words`, the first letter of each word defaults to a capital letter; a'
        'll other letters default to lowercase\n*   `characters`, all letters sho'
        'uld default to uppercase',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/autocapita'
        'lize'),
    ],
  ),
  HtmlAttributeData('class',
    description: HtmlMarkupContent(
      'markdown',
      'A space-separated list of the classes of the element. Classes allows CSS'
        ' and JavaScript to select and access specific elements via the [class se'
        'lectors](https://developer.mozilla.org/docs/Web/CSS/Class_selectors) or '
        'functions like the method [`Document.getElementsByClassName()`](https://'
        'developer.mozilla.org/docs/Web/API/Document/getElementsByClassName "retu'
        'rns an array-like object of all child elements which have all of the giv'
        'en class names.").',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/class'),
    ],
  ),
  HtmlAttributeData('contenteditable',
    description: HtmlMarkupContent(
      'markdown',
      'An enumerated attribute indicating if the element should be editable by '
        'the user. If so, the browser modifies its widget to allow editing. The a'
        'ttribute must take one of the following values:\n\n*   `true` or the _em'
        'pty string_, which indicates that the element must be editable;\n*   `fa'
        'lse`, which indicates that the element must not be editable.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/contentedi'
        'table'),
    ],
  ),
  HtmlAttributeData('contextmenu',
    description: HtmlMarkupContent(
      'markdown',
      'The `[**id**](#attr-id)` of a [`<menu>`](https://developer.mozilla.org/d'
        'ocs/Web/HTML/Element/menu "The HTML <menu> element represents a group of'
        ' commands that a user can perform or activate. This includes both list m'
        'enus, which might appear across the top of a screen, as well as context '
        'menus, such as those that might appear underneath a button after it has '
        'been clicked.") to use as the contextual menu for this element.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/contextmen'
        'u'),
    ],
  ),
  HtmlAttributeData('dir',
    description: HtmlMarkupContent(
      'markdown',
      'An enumerated attribute indicating the directionality of the element\'s '
        'text. It can have the following values:\n\n*   `ltr`, which means _left '
        'to right_ and is to be used for languages that are written from the left'
        ' to the right (like English);\n*   `rtl`, which means _right to left_ an'
        'd is to be used for languages that are written from the right to the lef'
        't (like Arabic);\n*   `auto`, which lets the user agent decide. It uses '
        'a basic algorithm as it parses the characters inside the element until i'
        't finds a character with a strong directionality, then it applies that d'
        'irectionality to the whole element.',
    ),
    valueSet: 'd',
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/dir'),
    ],
  ),
  HtmlAttributeData('draggable',
    description: HtmlMarkupContent(
      'markdown',
      'An enumerated attribute indicating whether the element can be dragged, u'
        'sing the [Drag and Drop API](https://developer.mozilla.org/docs/DragDrop'
        '/Drag_and_Drop). It can have the following values:\n\n*   `true`, which '
        'indicates that the element may be dragged\n*   `false`, which indicates '
        'that the element may not be dragged.',
    ),
    valueSet: 'b',
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/draggable'),
    ],
  ),
  HtmlAttributeData('dropzone',
    description: HtmlMarkupContent(
      'markdown',
      'An enumerated attribute indicating what types of content can be dropped '
        'on an element, using the [Drag and Drop API](https://developer.mozilla.o'
        'rg/docs/DragDrop/Drag_and_Drop). It can have the following values:\n\n* '
        '  `copy`, which indicates that dropping will create a copy of the elemen'
        't that was dragged\n*   `move`, which indicates that the element that wa'
        's dragged will be moved to this new location.\n*   `link`, will create a'
        ' link to the dragged data.',
    ),
  ),
  HtmlAttributeData('exportparts',
    description: HtmlMarkupContent(
      'markdown',
      'Used to transitively export shadow parts from a nested shadow tree into '
        'a containing light tree.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/exportpart'
        's'),
    ],
  ),
  HtmlAttributeData('hidden',
    description: HtmlMarkupContent(
      'markdown',
      'A Boolean attribute indicates that the element is not yet, or is no long'
        'er, _relevant_. For example, it can be used to hide elements of the page'
        ' that can\'t be used until the login process has been completed. The bro'
        'wser won\'t render such elements. This attribute must not be used to hid'
        'e content that could legitimately be shown.',
    ),
    valueSet: 'v',
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/hidden'),
    ],
  ),
  HtmlAttributeData('id',
    description: HtmlMarkupContent(
      'markdown',
      'Defines a unique identifier (ID) which must be unique in the whole docum'
        'ent. Its purpose is to identify the element when linking (using a fragme'
        'nt identifier), scripting, or styling (with CSS).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/id'),
    ],
  ),
  HtmlAttributeData('inputmode',
    description: HtmlMarkupContent(
      'markdown',
      'Provides a hint to browsers as to the type of virtual keyboard configura'
        'tion to use when editing this element or its contents. Used primarily on'
        ' [`<input>`](https://developer.mozilla.org/docs/Web/HTML/Element/input "'
        'The HTML <input> element is used to create interactive controls for web-'
        'based forms in order to accept data from the user; a wide variety of typ'
        'es of input data and control widgets are available, depending on the dev'
        'ice and user agent.") elements, but is usable on any element while in `['
        'contenteditable](https://developer.mozilla.org/docs/Web/HTML/Global_attr'
        'ibutes#attr-contenteditable)` mode.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/inputmode'),
    ],
  ),
  HtmlAttributeData('is',
    description: HtmlMarkupContent(
      'markdown',
      'Allows you to specify that a standard HTML element should behave like a '
        'registered custom built-in element (see [Using custom elements](https://'
        'developer.mozilla.org/docs/Web/Web_Components/Using_custom_elements) for'
        ' more details).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/is'),
    ],
  ),
  HtmlAttributeData('itemid',
    description: HtmlMarkupContent(
      'markdown',
      'The unique, global identifier of an item.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/itemid'),
    ],
  ),
  HtmlAttributeData('itemprop',
    description: HtmlMarkupContent(
      'markdown',
      'Used to add properties to an item. Every HTML element may have an `itemp'
        'rop` attribute specified, where an `itemprop` consists of a name and val'
        'ue pair.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/itemprop'),
    ],
  ),
  HtmlAttributeData('itemref',
    description: HtmlMarkupContent(
      'markdown',
      'Properties that are not descendants of an element with the `itemscope` a'
        'ttribute can be associated with the item using an `itemref`. It provides'
        ' a list of element ids (not `itemid`s) with additional properties elsewh'
        'ere in the document.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/itemref'),
    ],
  ),
  HtmlAttributeData('itemscope',
    description: HtmlMarkupContent(
      'markdown',
      '`itemscope` (usually) works along with `[itemtype](https://developer.moz'
        'illa.org/docs/Web/HTML/Global_attributes#attr-itemtype)` to specify that'
        ' the HTML contained in a block is about a particular item. `itemscope` c'
        'reates the Item and defines the scope of the `itemtype` associated with '
        'it. `itemtype` is a valid URL of a vocabulary (such as [schema.org](http'
        's://schema.org/)) that describes the item and its properties context.',
    ),
    valueSet: 'v',
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/itemscope'),
    ],
  ),
  HtmlAttributeData('itemtype',
    description: HtmlMarkupContent(
      'markdown',
      'Specifies the URL of the vocabulary that will be used to define `itempro'
        'p`s (item properties) in the data structure. `[itemscope](https://develo'
        'per.mozilla.org/docs/Web/HTML/Global_attributes#attr-itemscope)` is used'
        ' to set the scope of where in the data structure the vocabulary set by `'
        'itemtype` will be active.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/itemtype'),
    ],
  ),
  HtmlAttributeData('lang',
    description: HtmlMarkupContent(
      'markdown',
      'Helps define the language of an element: the language that non-editable '
        'elements are in, or the language that editable elements should be writte'
        'n in by the user. The attribute contains one “language tag” (made of hyp'
        'hen-separated “language subtags”) in the format defined in [_Tags for Id'
        'entifying Languages (BCP47)_](https://www.ietf.org/rfc/bcp/bcp47.txt). ['
        '**xml:lang**](#attr-xml:lang) has priority over it.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/lang'),
    ],
  ),
  HtmlAttributeData('part',
    description: HtmlMarkupContent(
      'markdown',
      'A space-separated list of the part names of the element. Part names allo'
        'ws CSS to select and style specific elements in a shadow tree via the [`'
        '::part`](https://developer.mozilla.org/docs/Web/CSS/::part "The ::part C'
        'SS pseudo-element represents any element within a shadow tree that has a'
        ' matching part attribute.") pseudo-element.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/part'),
    ],
  ),
  HtmlAttributeData('role',
    valueSet: 'roles',
  ),
  HtmlAttributeData('slot',
    description: HtmlMarkupContent(
      'markdown',
      'Assigns a slot in a [shadow DOM](https://developer.mozilla.org/docs/Web/'
        'Web_Components/Shadow_DOM) shadow tree to an element: An element with a '
        '`slot` attribute is assigned to the slot created by the [`<slot>`](https'
        '://developer.mozilla.org/docs/Web/HTML/Element/slot "The HTML <slot> ele'
        'ment—part of the Web Components technology suite—is a placeholder inside'
        ' a web component that you can fill with your own markup, which lets you '
        'create separate DOM trees and present them together.") element whose `[n'
        'ame](https://developer.mozilla.org/docs/Web/HTML/Element/slot#attr-name)'
        '` attribute\'s value matches that `slot` attribute\'s value.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/slot'),
    ],
  ),
  HtmlAttributeData('spellcheck',
    description: HtmlMarkupContent(
      'markdown',
      'An enumerated attribute defines whether the element may be checked for s'
        'pelling errors. It may have the following values:\n\n*   `true`, which i'
        'ndicates that the element should be, if possible, checked for spelling e'
        'rrors;\n*   `false`, which indicates that the element should not be chec'
        'ked for spelling errors.',
    ),
    valueSet: 'b',
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/spellcheck'),
    ],
  ),
  HtmlAttributeData('style',
    description: HtmlMarkupContent(
      'markdown',
      'Contains [CSS](https://developer.mozilla.org/docs/Web/CSS) styling decla'
        'rations to be applied to the element. Note that it is recommended for st'
        'yles to be defined in a separate file or files. This attribute and the ['
        '`<style>`](https://developer.mozilla.org/docs/Web/HTML/Element/style "Th'
        'e HTML <style> element contains style information for a document, or par'
        't of a document.") element have mainly the purpose of allowing for quick'
        ' styling, for example for testing purposes.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/style'),
    ],
  ),
  HtmlAttributeData('tabindex',
    description: HtmlMarkupContent(
      'markdown',
      'An integer attribute indicating if the element can take input focus (is '
        '_focusable_), if it should participate to sequential keyboard navigation'
        ', and if so, at what position. It can take several values:\n\n*   a _neg'
        'ative value_ means that the element should be focusable, but should not '
        'be reachable via sequential keyboard navigation;\n*   `0` means that the'
        ' element should be focusable and reachable via sequential keyboard navig'
        'ation, but its relative order is defined by the platform convention;\n* '
        '  a _positive value_ means that the element should be focusable and reac'
        'hable via sequential keyboard navigation; the order in which the element'
        's are focused is the increasing value of the [**tabindex**](#attr-tabind'
        'ex). If several elements share the same tabindex, their relative order f'
        'ollows their relative positions in the document.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/tabindex'),
    ],
  ),
  HtmlAttributeData('title',
    description: HtmlMarkupContent(
      'markdown',
      'Contains a text representing advisory information related to the element'
        ' it belongs to. Such information can typically, but not necessarily, be '
        'presented to the user as a tooltip.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/title'),
    ],
  ),
  HtmlAttributeData('translate',
    description: HtmlMarkupContent(
      'markdown',
      'An enumerated attribute that is used to specify whether an element\'s at'
        'tribute values and the values of its [`Text`](https://developer.mozilla.'
        'org/docs/Web/API/Text "The Text interface represents the textual content'
        ' of Element or Attr. If an element has no markup within its content, it '
        'has a single child implementing Text that contains the element\'s text. '
        'However, if the element contains markup, it is parsed into information i'
        'tems and Text nodes that form its children.") node children are to be tr'
        'anslated when the page is localized, or whether to leave them unchanged.'
        ' It can have the following values:\n\n*   empty string and `yes`, which '
        'indicates that the element will be translated.\n*   `no`, which indicate'
        's that the element will not be translated.',
    ),
    valueSet: 'y',
    references: <HtmlDataReference>[
      HtmlDataReference('MDN Reference', 'https://developer.mozilla.org/docs/Web/HTML/Global_attributes/translate'),
    ],
  ),
  HtmlAttributeData('onabort',
    description: HtmlMarkupContent(
      'markdown',
      'The loading of a resource has been aborted.',
    ),
  ),
  HtmlAttributeData('onblur',
    description: HtmlMarkupContent(
      'markdown',
      'An element has lost focus (does not bubble).',
    ),
  ),
  HtmlAttributeData('oncanplay',
    description: HtmlMarkupContent(
      'markdown',
      'The user agent can play the media, but estimates that not enough data ha'
        's been loaded to play the media up to its end without having to stop for'
        ' further buffering of content.',
    ),
  ),
  HtmlAttributeData('oncanplaythrough',
    description: HtmlMarkupContent(
      'markdown',
      'The user agent can play the media up to its end without having to stop f'
        'or further buffering of content.',
    ),
  ),
  HtmlAttributeData('onchange',
    description: HtmlMarkupContent(
      'markdown',
      'The change event is fired for <input>, <select>, and <textarea> elements'
        ' when a change to the element\'s value is committed by the user.',
    ),
  ),
  HtmlAttributeData('onclick',
    description: HtmlMarkupContent(
      'markdown',
      'A pointing device button has been pressed and released on an element.',
    ),
  ),
  HtmlAttributeData('oncontextmenu',
    description: HtmlMarkupContent(
      'markdown',
      'The right button of the mouse is clicked (before the context menu is dis'
        'played).',
    ),
  ),
  HtmlAttributeData('ondblclick',
    description: HtmlMarkupContent(
      'markdown',
      'A pointing device button is clicked twice on an element.',
    ),
  ),
  HtmlAttributeData('ondrag',
    description: HtmlMarkupContent(
      'markdown',
      'An element or text selection is being dragged (every 350ms).',
    ),
  ),
  HtmlAttributeData('ondragend',
    description: HtmlMarkupContent(
      'markdown',
      'A drag operation is being ended (by releasing a mouse button or hitting '
        'the escape key).',
    ),
  ),
  HtmlAttributeData('ondragenter',
    description: HtmlMarkupContent(
      'markdown',
      'A dragged element or text selection enters a valid drop target.',
    ),
  ),
  HtmlAttributeData('ondragleave',
    description: HtmlMarkupContent(
      'markdown',
      'A dragged element or text selection leaves a valid drop target.',
    ),
  ),
  HtmlAttributeData('ondragover',
    description: HtmlMarkupContent(
      'markdown',
      'An element or text selection is being dragged over a valid drop target ('
        'every 350ms).',
    ),
  ),
  HtmlAttributeData('ondragstart',
    description: HtmlMarkupContent(
      'markdown',
      'The user starts dragging an element or text selection.',
    ),
  ),
  HtmlAttributeData('ondrop',
    description: HtmlMarkupContent(
      'markdown',
      'An element is dropped on a valid drop target.',
    ),
  ),
  HtmlAttributeData('ondurationchange',
    description: HtmlMarkupContent(
      'markdown',
      'The duration attribute has been updated.',
    ),
  ),
  HtmlAttributeData('onemptied',
    description: HtmlMarkupContent(
      'markdown',
      'The media has become empty; for example, this event is sent if the media'
        ' has already been loaded (or partially loaded), and the load() method is'
        ' called to reload it.',
    ),
  ),
  HtmlAttributeData('onended',
    description: HtmlMarkupContent(
      'markdown',
      'Playback has stopped because the end of the media was reached.',
    ),
  ),
  HtmlAttributeData('onerror',
    description: HtmlMarkupContent(
      'markdown',
      'A resource failed to load.',
    ),
  ),
  HtmlAttributeData('onfocus',
    description: HtmlMarkupContent(
      'markdown',
      'An element has received focus (does not bubble).',
    ),
  ),
  HtmlAttributeData('onformchange'),
  HtmlAttributeData('onforminput'),
  HtmlAttributeData('oninput',
    description: HtmlMarkupContent(
      'markdown',
      'The value of an element changes or the content of an element with the at'
        'tribute contenteditable is modified.',
    ),
  ),
  HtmlAttributeData('oninvalid',
    description: HtmlMarkupContent(
      'markdown',
      'A submittable element has been checked and doesn\'t satisfy its constrai'
        'nts.',
    ),
  ),
  HtmlAttributeData('onkeydown',
    description: HtmlMarkupContent(
      'markdown',
      'A key is pressed down.',
    ),
  ),
  HtmlAttributeData('onkeypress',
    description: HtmlMarkupContent(
      'markdown',
      'A key is pressed down and that key normally produces a character value ('
        'use input instead).',
    ),
  ),
  HtmlAttributeData('onkeyup',
    description: HtmlMarkupContent(
      'markdown',
      'A key is released.',
    ),
  ),
  HtmlAttributeData('onload',
    description: HtmlMarkupContent(
      'markdown',
      'A resource and its dependent resources have finished loading.',
    ),
  ),
  HtmlAttributeData('onloadeddata',
    description: HtmlMarkupContent(
      'markdown',
      'The first frame of the media has finished loading.',
    ),
  ),
  HtmlAttributeData('onloadedmetadata',
    description: HtmlMarkupContent(
      'markdown',
      'The metadata has been loaded.',
    ),
  ),
  HtmlAttributeData('onloadstart',
    description: HtmlMarkupContent(
      'markdown',
      'Progress has begun.',
    ),
  ),
  HtmlAttributeData('onmousedown',
    description: HtmlMarkupContent(
      'markdown',
      'A pointing device button (usually a mouse) is pressed on an element.',
    ),
  ),
  HtmlAttributeData('onmousemove',
    description: HtmlMarkupContent(
      'markdown',
      'A pointing device is moved over an element.',
    ),
  ),
  HtmlAttributeData('onmouseout',
    description: HtmlMarkupContent(
      'markdown',
      'A pointing device is moved off the element that has the listener attache'
        'd or off one of its children.',
    ),
  ),
  HtmlAttributeData('onmouseover',
    description: HtmlMarkupContent(
      'markdown',
      'A pointing device is moved onto the element that has the listener attach'
        'ed or onto one of its children.',
    ),
  ),
  HtmlAttributeData('onmouseup',
    description: HtmlMarkupContent(
      'markdown',
      'A pointing device button is released over an element.',
    ),
  ),
  HtmlAttributeData('onmousewheel'),
  HtmlAttributeData('onmouseenter',
    description: HtmlMarkupContent(
      'markdown',
      'A pointing device is moved onto the element that has the listener attach'
        'ed.',
    ),
  ),
  HtmlAttributeData('onmouseleave',
    description: HtmlMarkupContent(
      'markdown',
      'A pointing device is moved off the element that has the listener attache'
        'd.',
    ),
  ),
  HtmlAttributeData('onpause',
    description: HtmlMarkupContent(
      'markdown',
      'Playback has been paused.',
    ),
  ),
  HtmlAttributeData('onplay',
    description: HtmlMarkupContent(
      'markdown',
      'Playback has begun.',
    ),
  ),
  HtmlAttributeData('onplaying',
    description: HtmlMarkupContent(
      'markdown',
      'Playback is ready to start after having been paused or delayed due to la'
        'ck of data.',
    ),
  ),
  HtmlAttributeData('onprogress',
    description: HtmlMarkupContent(
      'markdown',
      'In progress.',
    ),
  ),
  HtmlAttributeData('onratechange',
    description: HtmlMarkupContent(
      'markdown',
      'The playback rate has changed.',
    ),
  ),
  HtmlAttributeData('onreset',
    description: HtmlMarkupContent(
      'markdown',
      'A form is reset.',
    ),
  ),
  HtmlAttributeData('onresize',
    description: HtmlMarkupContent(
      'markdown',
      'The document view has been resized.',
    ),
  ),
  HtmlAttributeData('onreadystatechange',
    description: HtmlMarkupContent(
      'markdown',
      'The readyState attribute of a document has changed.',
    ),
  ),
  HtmlAttributeData('onscroll',
    description: HtmlMarkupContent(
      'markdown',
      'The document view or an element has been scrolled.',
    ),
  ),
  HtmlAttributeData('onseeked',
    description: HtmlMarkupContent(
      'markdown',
      'A seek operation completed.',
    ),
  ),
  HtmlAttributeData('onseeking',
    description: HtmlMarkupContent(
      'markdown',
      'A seek operation began.',
    ),
  ),
  HtmlAttributeData('onselect',
    description: HtmlMarkupContent(
      'markdown',
      'Some text is being selected.',
    ),
  ),
  HtmlAttributeData('onshow',
    description: HtmlMarkupContent(
      'markdown',
      'A contextmenu event was fired on/bubbled to an element that has a contex'
        'tmenu attribute',
    ),
  ),
  HtmlAttributeData('onstalled',
    description: HtmlMarkupContent(
      'markdown',
      'The user agent is trying to fetch media data, but data is unexpectedly n'
        'ot forthcoming.',
    ),
  ),
  HtmlAttributeData('onsubmit',
    description: HtmlMarkupContent(
      'markdown',
      'A form is submitted.',
    ),
  ),
  HtmlAttributeData('onsuspend',
    description: HtmlMarkupContent(
      'markdown',
      'Media data loading has been suspended.',
    ),
  ),
  HtmlAttributeData('ontimeupdate',
    description: HtmlMarkupContent(
      'markdown',
      'The time indicated by the currentTime attribute has been updated.',
    ),
  ),
  HtmlAttributeData('onvolumechange',
    description: HtmlMarkupContent(
      'markdown',
      'The volume has changed.',
    ),
  ),
  HtmlAttributeData('onwaiting',
    description: HtmlMarkupContent(
      'markdown',
      'Playback has stopped because of a temporary lack of data.',
    ),
  ),
  HtmlAttributeData('onpointercancel',
    description: HtmlMarkupContent(
      'markdown',
      'The pointer is unlikely to produce any more events.',
    ),
  ),
  HtmlAttributeData('onpointerdown',
    description: HtmlMarkupContent(
      'markdown',
      'The pointer enters the active buttons state.',
    ),
  ),
  HtmlAttributeData('onpointerenter',
    description: HtmlMarkupContent(
      'markdown',
      'Pointing device is moved inside the hit-testing boundary.',
    ),
  ),
  HtmlAttributeData('onpointerleave',
    description: HtmlMarkupContent(
      'markdown',
      'Pointing device is moved out of the hit-testing boundary.',
    ),
  ),
  HtmlAttributeData('onpointerlockchange',
    description: HtmlMarkupContent(
      'markdown',
      'The pointer was locked or released.',
    ),
  ),
  HtmlAttributeData('onpointerlockerror',
    description: HtmlMarkupContent(
      'markdown',
      'It was impossible to lock the pointer for technical reasons or because t'
        'he permission was denied.',
    ),
  ),
  HtmlAttributeData('onpointermove',
    description: HtmlMarkupContent(
      'markdown',
      'The pointer changed coordinates.',
    ),
  ),
  HtmlAttributeData('onpointerout',
    description: HtmlMarkupContent(
      'markdown',
      'The pointing device moved out of hit-testing boundary or leaves detectab'
        'le hover range.',
    ),
  ),
  HtmlAttributeData('onpointerover',
    description: HtmlMarkupContent(
      'markdown',
      'The pointing device is moved into the hit-testing boundary.',
    ),
  ),
  HtmlAttributeData('onpointerup',
    description: HtmlMarkupContent(
      'markdown',
      'The pointer leaves the active buttons state.',
    ),
  ),
  HtmlAttributeData('aria-activedescendant',
    description: HtmlMarkupContent(
      'markdown',
      'Identifies the currently active element when DOM focus is on a [`composi'
        'te`](https://www.w3.org/TR/wai-aria-1.1/#composite) widget, [`textbox`]('
        'https://www.w3.org/TR/wai-aria-1.1/#textbox), [`group`](https://www.w3.o'
        'rg/TR/wai-aria-1.1/#group), or [`application`](https://www.w3.org/TR/wai'
        '-aria-1.1/#application).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-activedescendant'),
    ],
  ),
  HtmlAttributeData('aria-atomic',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates whether [assistive technologies](https://www.w3.org/TR/wai-ari'
        'a-1.1/#dfn-assistive-technology) will present all, or only parts of, the'
        ' changed region based on the change notifications defined by the [`aria-'
        'relevant`](https://www.w3.org/TR/wai-aria-1.1/#aria-relevant) attribute.',
    ),
    valueSet: 'b',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-atomic'),
    ],
  ),
  HtmlAttributeData('aria-autocomplete',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates whether inputting text could trigger display of one or more pr'
        'edictions of the user\'s intended value for an input and specifies how p'
        'redictions would be presented if they are made.',
    ),
    valueSet: 'autocomplete',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-autocomplete'),
    ],
  ),
  HtmlAttributeData('aria-busy',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates an element is being modified and that assistive technologies _'
        'MAY_ want to wait until the modifications are complete before exposing t'
        'hem to the user.',
    ),
    valueSet: 'b',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-busy'),
    ],
  ),
  HtmlAttributeData('aria-checked',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates the current "checked" [state](https://www.w3.org/TR/wai-aria-1'
        '.1/#dfn-state) of checkboxes, radio buttons, and other [widgets](https:/'
        '/www.w3.org/TR/wai-aria-1.1/#dfn-widget). See related [`aria-pressed`](h'
        'ttps://www.w3.org/TR/wai-aria-1.1/#aria-pressed) and [`aria-selected`](h'
        'ttps://www.w3.org/TR/wai-aria-1.1/#aria-selected).',
    ),
    valueSet: 'tristate',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-checked'),
    ],
  ),
  HtmlAttributeData('aria-colcount',
    description: HtmlMarkupContent(
      'markdown',
      'Defines the total number of columns in a [`table`](https://www.w3.org/TR'
        '/wai-aria-1.1/#table), [`grid`](https://www.w3.org/TR/wai-aria-1.1/#grid'
        '), or [`treegrid`](https://www.w3.org/TR/wai-aria-1.1/#treegrid). See re'
        'lated [`aria-colindex`](https://www.w3.org/TR/wai-aria-1.1/#aria-colinde'
        'x).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-colcount'),
    ],
  ),
  HtmlAttributeData('aria-colindex',
    description: HtmlMarkupContent(
      'markdown',
      'Defines an [element\'s](https://www.w3.org/TR/wai-aria-1.1/#dfn-element)'
        ' column index or position with respect to the total number of columns wi'
        'thin a [`table`](https://www.w3.org/TR/wai-aria-1.1/#table), [`grid`](ht'
        'tps://www.w3.org/TR/wai-aria-1.1/#grid), or [`treegrid`](https://www.w3.'
        'org/TR/wai-aria-1.1/#treegrid). See related [`aria-colcount`](https://ww'
        'w.w3.org/TR/wai-aria-1.1/#aria-colcount) and [`aria-colspan`](https://ww'
        'w.w3.org/TR/wai-aria-1.1/#aria-colspan).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-colindex'),
    ],
  ),
  HtmlAttributeData('aria-colspan',
    description: HtmlMarkupContent(
      'markdown',
      'Defines the number of columns spanned by a cell or gridcell within a [`t'
        'able`](https://www.w3.org/TR/wai-aria-1.1/#table), [`grid`](https://www.'
        'w3.org/TR/wai-aria-1.1/#grid), or [`treegrid`](https://www.w3.org/TR/wai'
        '-aria-1.1/#treegrid). See related [`aria-colindex`](https://www.w3.org/T'
        'R/wai-aria-1.1/#aria-colindex) and [`aria-rowspan`](https://www.w3.org/T'
        'R/wai-aria-1.1/#aria-rowspan).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-colspan'),
    ],
  ),
  HtmlAttributeData('aria-controls',
    description: HtmlMarkupContent(
      'markdown',
      'Identifies the [element](https://www.w3.org/TR/wai-aria-1.1/#dfn-element'
        ') (or elements) whose contents or presence are controlled by the current'
        ' element. See related [`aria-owns`](https://www.w3.org/TR/wai-aria-1.1/#'
        'aria-owns).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-controls'),
    ],
  ),
  HtmlAttributeData('aria-current',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates the [element](https://www.w3.org/TR/wai-aria-1.1/#dfn-element)'
        ' that represents the current item within a container or set of related e'
        'lements.',
    ),
    valueSet: 'current',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-current'),
    ],
  ),
  HtmlAttributeData('aria-describedby',
    description: HtmlMarkupContent(
      'markdown',
      'Identifies the [element](https://www.w3.org/TR/wai-aria-1.1/#dfn-element'
        ') (or elements) that describes the [object](https://www.w3.org/TR/wai-ar'
        'ia-1.1/#dfn-object). See related [`aria-labelledby`](https://www.w3.org/'
        'TR/wai-aria-1.1/#aria-labelledby).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-describedby'),
    ],
  ),
  HtmlAttributeData('aria-disabled',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates that the [element](https://www.w3.org/TR/wai-aria-1.1/#dfn-ele'
        'ment) is [perceivable](https://www.w3.org/TR/wai-aria-1.1/#dfn-perceivab'
        'le) but disabled, so it is not editable or otherwise [operable](https://'
        'www.w3.org/TR/wai-aria-1.1/#dfn-operable). See related [`aria-hidden`](h'
        'ttps://www.w3.org/TR/wai-aria-1.1/#aria-hidden) and [`aria-readonly`](ht'
        'tps://www.w3.org/TR/wai-aria-1.1/#aria-readonly).',
    ),
    valueSet: 'b',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-disabled'),
    ],
  ),
  HtmlAttributeData('aria-dropeffect',
    description: HtmlMarkupContent(
      'markdown',
      '\\[Deprecated in ARIA 1.1\\] Indicates what functions can be performed w'
        'hen a dragged object is released on the drop target.',
    ),
    valueSet: 'dropeffect',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-dropeffect'),
    ],
  ),
  HtmlAttributeData('aria-errormessage',
    description: HtmlMarkupContent(
      'markdown',
      'Identifies the [element](https://www.w3.org/TR/wai-aria-1.1/#dfn-element'
        ') that provides an error message for the [object](https://www.w3.org/TR/'
        'wai-aria-1.1/#dfn-object). See related [`aria-invalid`](https://www.w3.o'
        'rg/TR/wai-aria-1.1/#aria-invalid) and [`aria-describedby`](https://www.w'
        '3.org/TR/wai-aria-1.1/#aria-describedby).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-errormessage'),
    ],
  ),
  HtmlAttributeData('aria-expanded',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates whether the element, or another grouping element it controls, '
        'is currently expanded or collapsed.',
    ),
    valueSet: 'u',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-expanded'),
    ],
  ),
  HtmlAttributeData('aria-flowto',
    description: HtmlMarkupContent(
      'markdown',
      'Identifies the next [element](https://www.w3.org/TR/wai-aria-1.1/#dfn-el'
        'ement) (or elements) in an alternate reading order of content which, at '
        'the user\'s discretion, allows assistive technology to override the gene'
        'ral default of reading in document source order.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-flowto'),
    ],
  ),
  HtmlAttributeData('aria-grabbed',
    description: HtmlMarkupContent(
      'markdown',
      '\\[Deprecated in ARIA 1.1\\] Indicates an element\'s "grabbed" [state](h'
        'ttps://www.w3.org/TR/wai-aria-1.1/#dfn-state) in a drag-and-drop operati'
        'on.',
    ),
    valueSet: 'u',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-grabbed'),
    ],
  ),
  HtmlAttributeData('aria-haspopup',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates the availability and type of interactive popup element, such a'
        's menu or dialog, that can be triggered by an [element](https://www.w3.o'
        'rg/TR/wai-aria-1.1/#dfn-element).',
    ),
    valueSet: 'haspopup',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-haspopup'),
    ],
  ),
  HtmlAttributeData('aria-hidden',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates whether the [element](https://www.w3.org/TR/wai-aria-1.1/#dfn-'
        'element) is exposed to an accessibility API. See related [`aria-disabled'
        '`](https://www.w3.org/TR/wai-aria-1.1/#aria-disabled).',
    ),
    valueSet: 'b',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-hidden'),
    ],
  ),
  HtmlAttributeData('aria-invalid',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates the entered value does not conform to the format expected by t'
        'he application. See related [`aria-errormessage`](https://www.w3.org/TR/'
        'wai-aria-1.1/#aria-errormessage).',
    ),
    valueSet: 'invalid',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-invalid'),
    ],
  ),
  HtmlAttributeData('aria-label',
    description: HtmlMarkupContent(
      'markdown',
      'Defines a string value that labels the current element. See related [`ar'
        'ia-labelledby`](https://www.w3.org/TR/wai-aria-1.1/#aria-labelledby).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-label'),
    ],
  ),
  HtmlAttributeData('aria-labelledby',
    description: HtmlMarkupContent(
      'markdown',
      'Identifies the [element](https://www.w3.org/TR/wai-aria-1.1/#dfn-element'
        ') (or elements) that labels the current element. See related [`aria-desc'
        'ribedby`](https://www.w3.org/TR/wai-aria-1.1/#aria-describedby).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-labelledby'),
    ],
  ),
  HtmlAttributeData('aria-level',
    description: HtmlMarkupContent(
      'markdown',
      'Defines the hierarchical level of an [element](https://www.w3.org/TR/wai'
        '-aria-1.1/#dfn-element) within a structure.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-level'),
    ],
  ),
  HtmlAttributeData('aria-live',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates that an [element](https://www.w3.org/TR/wai-aria-1.1/#dfn-elem'
        'ent) will be updated, and describes the types of updates the [user agent'
        's](https://www.w3.org/TR/wai-aria-1.1/#dfn-user-agent), [assistive techn'
        'ologies](https://www.w3.org/TR/wai-aria-1.1/#dfn-assistive-technology), '
        'and user can expect from the [live region](https://www.w3.org/TR/wai-ari'
        'a-1.1/#dfn-live-region).',
    ),
    valueSet: 'live',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-live'),
    ],
  ),
  HtmlAttributeData('aria-modal',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates whether an [element](https://www.w3.org/TR/wai-aria-1.1/#dfn-e'
        'lement) is modal when displayed.',
    ),
    valueSet: 'b',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-modal'),
    ],
  ),
  HtmlAttributeData('aria-multiline',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates whether a text box accepts multiple lines of input or only a s'
        'ingle line.',
    ),
    valueSet: 'b',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-multiline'),
    ],
  ),
  HtmlAttributeData('aria-multiselectable',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates that the user may select more than one item from the current s'
        'electable descendants.',
    ),
    valueSet: 'b',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-multiselectable'),
    ],
  ),
  HtmlAttributeData('aria-orientation',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates whether the element\'s orientation is horizontal, vertical, or'
        ' unknown/ambiguous.',
    ),
    valueSet: 'orientation',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-orientation'),
    ],
  ),
  HtmlAttributeData('aria-owns',
    description: HtmlMarkupContent(
      'markdown',
      'Identifies an [element](https://www.w3.org/TR/wai-aria-1.1/#dfn-element)'
        ' (or elements) in order to define a visual, functional, or contextual pa'
        'rent/child [relationship](https://www.w3.org/TR/wai-aria-1.1/#dfn-relati'
        'onship) between DOM elements where the DOM hierarchy cannot be used to r'
        'epresent the relationship. See related [`aria-controls`](https://www.w3.'
        'org/TR/wai-aria-1.1/#aria-controls).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-owns'),
    ],
  ),
  HtmlAttributeData('aria-placeholder',
    description: HtmlMarkupContent(
      'markdown',
      'Defines a short hint (a word or short phrase) intended to aid the user w'
        'ith data entry when the control has no value. A hint could be a sample v'
        'alue or a brief description of the expected format.',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-placeholder'),
    ],
  ),
  HtmlAttributeData('aria-posinset',
    description: HtmlMarkupContent(
      'markdown',
      'Defines an [element](https://www.w3.org/TR/wai-aria-1.1/#dfn-element)\'s'
        ' number or position in the current set of listitems or treeitems. Not re'
        'quired if all elements in the set are present in the DOM. See related [`'
        'aria-setsize`](https://www.w3.org/TR/wai-aria-1.1/#aria-setsize).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-posinset'),
    ],
  ),
  HtmlAttributeData('aria-pressed',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates the current "pressed" [state](https://www.w3.org/TR/wai-aria-1'
        '.1/#dfn-state) of toggle buttons. See related [`aria-checked`](https://w'
        'ww.w3.org/TR/wai-aria-1.1/#aria-checked) and [`aria-selected`](https://w'
        'ww.w3.org/TR/wai-aria-1.1/#aria-selected).',
    ),
    valueSet: 'tristate',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-pressed'),
    ],
  ),
  HtmlAttributeData('aria-readonly',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates that the [element](https://www.w3.org/TR/wai-aria-1.1/#dfn-ele'
        'ment) is not editable, but is otherwise [operable](https://www.w3.org/TR'
        '/wai-aria-1.1/#dfn-operable). See related [`aria-disabled`](https://www.'
        'w3.org/TR/wai-aria-1.1/#aria-disabled).',
    ),
    valueSet: 'b',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-readonly'),
    ],
  ),
  HtmlAttributeData('aria-relevant',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates what notifications the user agent will trigger when the access'
        'ibility tree within a live region is modified. See related [`aria-atomic'
        '`](https://www.w3.org/TR/wai-aria-1.1/#aria-atomic).',
    ),
    valueSet: 'relevant',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-relevant'),
    ],
  ),
  HtmlAttributeData('aria-required',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates that user input is required on the [element](https://www.w3.or'
        'g/TR/wai-aria-1.1/#dfn-element) before a form may be submitted.',
    ),
    valueSet: 'b',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-required'),
    ],
  ),
  HtmlAttributeData('aria-roledescription',
    description: HtmlMarkupContent(
      'markdown',
      'Defines a human-readable, author-localized description for the [role](ht'
        'tps://www.w3.org/TR/wai-aria-1.1/#dfn-role) of an [element](https://www.'
        'w3.org/TR/wai-aria-1.1/#dfn-element).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-roledescription'),
    ],
  ),
  HtmlAttributeData('aria-rowcount',
    description: HtmlMarkupContent(
      'markdown',
      'Defines the total number of rows in a [`table`](https://www.w3.org/TR/wa'
        'i-aria-1.1/#table), [`grid`](https://www.w3.org/TR/wai-aria-1.1/#grid), '
        'or [`treegrid`](https://www.w3.org/TR/wai-aria-1.1/#treegrid). See relat'
        'ed [`aria-rowindex`](https://www.w3.org/TR/wai-aria-1.1/#aria-rowindex).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-rowcount'),
    ],
  ),
  HtmlAttributeData('aria-rowindex',
    description: HtmlMarkupContent(
      'markdown',
      'Defines an [element\'s](https://www.w3.org/TR/wai-aria-1.1/#dfn-element)'
        ' row index or position with respect to the total number of rows within a'
        ' [`table`](https://www.w3.org/TR/wai-aria-1.1/#table), [`grid`](https://'
        'www.w3.org/TR/wai-aria-1.1/#grid), or [`treegrid`](https://www.w3.org/TR'
        '/wai-aria-1.1/#treegrid). See related [`aria-rowcount`](https://www.w3.o'
        'rg/TR/wai-aria-1.1/#aria-rowcount) and [`aria-rowspan`](https://www.w3.o'
        'rg/TR/wai-aria-1.1/#aria-rowspan).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-rowindex'),
    ],
  ),
  HtmlAttributeData('aria-rowspan',
    description: HtmlMarkupContent(
      'markdown',
      'Defines the number of rows spanned by a cell or gridcell within a [`tabl'
        'e`](https://www.w3.org/TR/wai-aria-1.1/#table), [`grid`](https://www.w3.'
        'org/TR/wai-aria-1.1/#grid), or [`treegrid`](https://www.w3.org/TR/wai-ar'
        'ia-1.1/#treegrid). See related [`aria-rowindex`](https://www.w3.org/TR/w'
        'ai-aria-1.1/#aria-rowindex) and [`aria-colspan`](https://www.w3.org/TR/w'
        'ai-aria-1.1/#aria-colspan).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-rowspan'),
    ],
  ),
  HtmlAttributeData('aria-selected',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates the current "selected" [state](https://www.w3.org/TR/wai-aria-'
        '1.1/#dfn-state) of various [widgets](https://www.w3.org/TR/wai-aria-1.1/'
        '#dfn-widget). See related [`aria-checked`](https://www.w3.org/TR/wai-ari'
        'a-1.1/#aria-checked) and [`aria-pressed`](https://www.w3.org/TR/wai-aria'
        '-1.1/#aria-pressed).',
    ),
    valueSet: 'u',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-selected'),
    ],
  ),
  HtmlAttributeData('aria-setsize',
    description: HtmlMarkupContent(
      'markdown',
      'Defines the number of items in the current set of listitems or treeitems'
        '. Not required if all elements in the set are present in the DOM. See re'
        'lated [`aria-posinset`](https://www.w3.org/TR/wai-aria-1.1/#aria-posinse'
        't).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-setsize'),
    ],
  ),
  HtmlAttributeData('aria-sort',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates if items in a table or grid are sorted in ascending or descend'
        'ing order.',
    ),
    valueSet: 'sort',
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-sort'),
    ],
  ),
  HtmlAttributeData('aria-valuemax',
    description: HtmlMarkupContent(
      'markdown',
      'Defines the maximum allowed value for a range [widget](https://www.w3.or'
        'g/TR/wai-aria-1.1/#dfn-widget).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-valuemax'),
    ],
  ),
  HtmlAttributeData('aria-valuemin',
    description: HtmlMarkupContent(
      'markdown',
      'Defines the minimum allowed value for a range [widget](https://www.w3.or'
        'g/TR/wai-aria-1.1/#dfn-widget).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-valuemin'),
    ],
  ),
  HtmlAttributeData('aria-valuenow',
    description: HtmlMarkupContent(
      'markdown',
      'Defines the current value for a range [widget](https://www.w3.org/TR/wai'
        '-aria-1.1/#dfn-widget). See related [`aria-valuetext`](https://www.w3.or'
        'g/TR/wai-aria-1.1/#aria-valuetext).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-valuenow'),
    ],
  ),
  HtmlAttributeData('aria-valuetext',
    description: HtmlMarkupContent(
      'markdown',
      'Defines the human readable text alternative of [`aria-valuenow`](https:/'
        '/www.w3.org/TR/wai-aria-1.1/#aria-valuenow) for a range [widget](https:/'
        '/www.w3.org/TR/wai-aria-1.1/#dfn-widget).',
    ),
    references: <HtmlDataReference>[
      HtmlDataReference('WAI-ARIA Reference', 'https://www.w3.org/TR/wai-aria-1.1/#aria-valuetext'),
    ],
  ),
  HtmlAttributeData('aria-details',
    description: HtmlMarkupContent(
      'markdown',
      'Identifies the [element](https://www.w3.org/TR/wai-aria-1.1/#dfn-element'
        ') that provides a detailed, extended description for the [object](https:'
        '//www.w3.org/TR/wai-aria-1.1/#dfn-object). See related [`aria-describedb'
        'y`](https://www.w3.org/TR/wai-aria-1.1/#aria-describedby).',
    ),
  ),
  HtmlAttributeData('aria-keyshortcuts',
    description: HtmlMarkupContent(
      'markdown',
      'Indicates keyboard shortcuts that an author has implemented to activate '
        'or give focus to an element.',
    ),
  ),
];

/// Named value sets (`valueSets` in the upstream data).
const List<HtmlValueSetData> htmlValueSets = <HtmlValueSetData>[
  HtmlValueSetData('b', <HtmlAttributeValueData>[
    HtmlAttributeValueData('true'),
    HtmlAttributeValueData('false'),
  ]),
  HtmlValueSetData('u', <HtmlAttributeValueData>[
    HtmlAttributeValueData('true'),
    HtmlAttributeValueData('false'),
    HtmlAttributeValueData('undefined'),
  ]),
  HtmlValueSetData('o', <HtmlAttributeValueData>[
    HtmlAttributeValueData('on'),
    HtmlAttributeValueData('off'),
  ]),
  HtmlValueSetData('y', <HtmlAttributeValueData>[
    HtmlAttributeValueData('yes'),
    HtmlAttributeValueData('no'),
  ]),
  HtmlValueSetData('w', <HtmlAttributeValueData>[
    HtmlAttributeValueData('soft'),
    HtmlAttributeValueData('hard'),
  ]),
  HtmlValueSetData('d', <HtmlAttributeValueData>[
    HtmlAttributeValueData('ltr'),
    HtmlAttributeValueData('rtl'),
    HtmlAttributeValueData('auto'),
  ]),
  HtmlValueSetData('m', <HtmlAttributeValueData>[
    HtmlAttributeValueData('get',
      description: HtmlMarkupContent(
        'markdown',
        'Corresponds to the HTTP [GET method](https://www.w3.org/Protocols/rfc261'
          '6/rfc2616-sec9.html#sec9.3); form data are appended to the `action` attr'
          'ibute URI with a \'?\' as separator, and the resulting URI is sent to th'
          'e server. Use this method when the form has no side-effects and contains'
          ' only ASCII characters.',
      ),
    ),
    HtmlAttributeValueData('post',
      description: HtmlMarkupContent(
        'markdown',
        'Corresponds to the HTTP [POST method](https://www.w3.org/Protocols/rfc26'
          '16/rfc2616-sec9.html#sec9.5); form data are included in the body of the '
          'form and sent to the server.',
      ),
    ),
    HtmlAttributeValueData('dialog',
      description: HtmlMarkupContent(
        'markdown',
        'Use when the form is inside a [`<dialog>`](https://developer.mozilla.org'
          '/en-US/docs/Web/HTML/Element/dialog) element to close the dialog when su'
          'bmitted.',
      ),
    ),
  ]),
  HtmlValueSetData('fm', <HtmlAttributeValueData>[
    HtmlAttributeValueData('get'),
    HtmlAttributeValueData('post'),
  ]),
  HtmlValueSetData('s', <HtmlAttributeValueData>[
    HtmlAttributeValueData('row'),
    HtmlAttributeValueData('col'),
    HtmlAttributeValueData('rowgroup'),
    HtmlAttributeValueData('colgroup'),
  ]),
  HtmlValueSetData('t', <HtmlAttributeValueData>[
    HtmlAttributeValueData('hidden'),
    HtmlAttributeValueData('text'),
    HtmlAttributeValueData('search'),
    HtmlAttributeValueData('tel'),
    HtmlAttributeValueData('url'),
    HtmlAttributeValueData('email'),
    HtmlAttributeValueData('password'),
    HtmlAttributeValueData('datetime'),
    HtmlAttributeValueData('date'),
    HtmlAttributeValueData('month'),
    HtmlAttributeValueData('week'),
    HtmlAttributeValueData('time'),
    HtmlAttributeValueData('datetime-local'),
    HtmlAttributeValueData('number'),
    HtmlAttributeValueData('range'),
    HtmlAttributeValueData('color'),
    HtmlAttributeValueData('checkbox'),
    HtmlAttributeValueData('radio'),
    HtmlAttributeValueData('file'),
    HtmlAttributeValueData('submit'),
    HtmlAttributeValueData('image'),
    HtmlAttributeValueData('reset'),
    HtmlAttributeValueData('button'),
  ]),
  HtmlValueSetData('im', <HtmlAttributeValueData>[
    HtmlAttributeValueData('verbatim'),
    HtmlAttributeValueData('latin'),
    HtmlAttributeValueData('latin-name'),
    HtmlAttributeValueData('latin-prose'),
    HtmlAttributeValueData('full-width-latin'),
    HtmlAttributeValueData('kana'),
    HtmlAttributeValueData('kana-name'),
    HtmlAttributeValueData('katakana'),
    HtmlAttributeValueData('numeric'),
    HtmlAttributeValueData('tel'),
    HtmlAttributeValueData('email'),
    HtmlAttributeValueData('url'),
  ]),
  HtmlValueSetData('bt', <HtmlAttributeValueData>[
    HtmlAttributeValueData('button'),
    HtmlAttributeValueData('submit'),
    HtmlAttributeValueData('reset'),
    HtmlAttributeValueData('menu'),
  ]),
  HtmlValueSetData('lt', <HtmlAttributeValueData>[
    HtmlAttributeValueData('1'),
    HtmlAttributeValueData('a'),
    HtmlAttributeValueData('A'),
    HtmlAttributeValueData('i'),
    HtmlAttributeValueData('I'),
  ]),
  HtmlValueSetData('mt', <HtmlAttributeValueData>[
    HtmlAttributeValueData('context'),
    HtmlAttributeValueData('toolbar'),
  ]),
  HtmlValueSetData('mit', <HtmlAttributeValueData>[
    HtmlAttributeValueData('command'),
    HtmlAttributeValueData('checkbox'),
    HtmlAttributeValueData('radio'),
  ]),
  HtmlValueSetData('et', <HtmlAttributeValueData>[
    HtmlAttributeValueData('application/x-www-form-urlencoded'),
    HtmlAttributeValueData('multipart/form-data'),
    HtmlAttributeValueData('text/plain'),
  ]),
  HtmlValueSetData('tk', <HtmlAttributeValueData>[
    HtmlAttributeValueData('subtitles'),
    HtmlAttributeValueData('captions'),
    HtmlAttributeValueData('descriptions'),
    HtmlAttributeValueData('chapters'),
    HtmlAttributeValueData('metadata'),
  ]),
  HtmlValueSetData('pl', <HtmlAttributeValueData>[
    HtmlAttributeValueData('none'),
    HtmlAttributeValueData('metadata'),
    HtmlAttributeValueData('auto'),
  ]),
  HtmlValueSetData('sh', <HtmlAttributeValueData>[
    HtmlAttributeValueData('circle'),
    HtmlAttributeValueData('default'),
    HtmlAttributeValueData('poly'),
    HtmlAttributeValueData('rect'),
  ]),
  HtmlValueSetData('xo', <HtmlAttributeValueData>[
    HtmlAttributeValueData('anonymous'),
    HtmlAttributeValueData('use-credentials'),
  ]),
  HtmlValueSetData('target', <HtmlAttributeValueData>[
    HtmlAttributeValueData('_self'),
    HtmlAttributeValueData('_blank'),
    HtmlAttributeValueData('_parent'),
    HtmlAttributeValueData('_top'),
  ]),
  HtmlValueSetData('sb', <HtmlAttributeValueData>[
    HtmlAttributeValueData('allow-forms'),
    HtmlAttributeValueData('allow-modals'),
    HtmlAttributeValueData('allow-pointer-lock'),
    HtmlAttributeValueData('allow-popups'),
    HtmlAttributeValueData('allow-popups-to-escape-sandbox'),
    HtmlAttributeValueData('allow-same-origin'),
    HtmlAttributeValueData('allow-scripts'),
    HtmlAttributeValueData('allow-top-navigation'),
  ]),
  HtmlValueSetData('tristate', <HtmlAttributeValueData>[
    HtmlAttributeValueData('true'),
    HtmlAttributeValueData('false'),
    HtmlAttributeValueData('mixed'),
    HtmlAttributeValueData('undefined'),
  ]),
  HtmlValueSetData('inputautocomplete', <HtmlAttributeValueData>[
    HtmlAttributeValueData('additional-name'),
    HtmlAttributeValueData('address-level1'),
    HtmlAttributeValueData('address-level2'),
    HtmlAttributeValueData('address-level3'),
    HtmlAttributeValueData('address-level4'),
    HtmlAttributeValueData('address-line1'),
    HtmlAttributeValueData('address-line2'),
    HtmlAttributeValueData('address-line3'),
    HtmlAttributeValueData('bday'),
    HtmlAttributeValueData('bday-year'),
    HtmlAttributeValueData('bday-day'),
    HtmlAttributeValueData('bday-month'),
    HtmlAttributeValueData('billing'),
    HtmlAttributeValueData('cc-additional-name'),
    HtmlAttributeValueData('cc-csc'),
    HtmlAttributeValueData('cc-exp'),
    HtmlAttributeValueData('cc-exp-month'),
    HtmlAttributeValueData('cc-exp-year'),
    HtmlAttributeValueData('cc-family-name'),
    HtmlAttributeValueData('cc-given-name'),
    HtmlAttributeValueData('cc-name'),
    HtmlAttributeValueData('cc-number'),
    HtmlAttributeValueData('cc-type'),
    HtmlAttributeValueData('country'),
    HtmlAttributeValueData('country-name'),
    HtmlAttributeValueData('current-password'),
    HtmlAttributeValueData('email'),
    HtmlAttributeValueData('family-name'),
    HtmlAttributeValueData('fax'),
    HtmlAttributeValueData('given-name'),
    HtmlAttributeValueData('home'),
    HtmlAttributeValueData('honorific-prefix'),
    HtmlAttributeValueData('honorific-suffix'),
    HtmlAttributeValueData('impp'),
    HtmlAttributeValueData('language'),
    HtmlAttributeValueData('mobile'),
    HtmlAttributeValueData('name'),
    HtmlAttributeValueData('new-password'),
    HtmlAttributeValueData('nickname'),
    HtmlAttributeValueData('off'),
    HtmlAttributeValueData('on'),
    HtmlAttributeValueData('organization'),
    HtmlAttributeValueData('organization-title'),
    HtmlAttributeValueData('pager'),
    HtmlAttributeValueData('photo'),
    HtmlAttributeValueData('postal-code'),
    HtmlAttributeValueData('sex'),
    HtmlAttributeValueData('shipping'),
    HtmlAttributeValueData('street-address'),
    HtmlAttributeValueData('tel-area-code'),
    HtmlAttributeValueData('tel'),
    HtmlAttributeValueData('tel-country-code'),
    HtmlAttributeValueData('tel-extension'),
    HtmlAttributeValueData('tel-local'),
    HtmlAttributeValueData('tel-local-prefix'),
    HtmlAttributeValueData('tel-local-suffix'),
    HtmlAttributeValueData('tel-national'),
    HtmlAttributeValueData('transaction-amount'),
    HtmlAttributeValueData('transaction-currency'),
    HtmlAttributeValueData('url'),
    HtmlAttributeValueData('username'),
    HtmlAttributeValueData('work'),
  ]),
  HtmlValueSetData('autocomplete', <HtmlAttributeValueData>[
    HtmlAttributeValueData('inline'),
    HtmlAttributeValueData('list'),
    HtmlAttributeValueData('both'),
    HtmlAttributeValueData('none'),
  ]),
  HtmlValueSetData('current', <HtmlAttributeValueData>[
    HtmlAttributeValueData('page'),
    HtmlAttributeValueData('step'),
    HtmlAttributeValueData('location'),
    HtmlAttributeValueData('date'),
    HtmlAttributeValueData('time'),
    HtmlAttributeValueData('true'),
    HtmlAttributeValueData('false'),
  ]),
  HtmlValueSetData('dropeffect', <HtmlAttributeValueData>[
    HtmlAttributeValueData('copy'),
    HtmlAttributeValueData('move'),
    HtmlAttributeValueData('link'),
    HtmlAttributeValueData('execute'),
    HtmlAttributeValueData('popup'),
    HtmlAttributeValueData('none'),
  ]),
  HtmlValueSetData('invalid', <HtmlAttributeValueData>[
    HtmlAttributeValueData('grammar'),
    HtmlAttributeValueData('false'),
    HtmlAttributeValueData('spelling'),
    HtmlAttributeValueData('true'),
  ]),
  HtmlValueSetData('live', <HtmlAttributeValueData>[
    HtmlAttributeValueData('off'),
    HtmlAttributeValueData('polite'),
    HtmlAttributeValueData('assertive'),
  ]),
  HtmlValueSetData('orientation', <HtmlAttributeValueData>[
    HtmlAttributeValueData('vertical'),
    HtmlAttributeValueData('horizontal'),
    HtmlAttributeValueData('undefined'),
  ]),
  HtmlValueSetData('relevant', <HtmlAttributeValueData>[
    HtmlAttributeValueData('additions'),
    HtmlAttributeValueData('removals'),
    HtmlAttributeValueData('text'),
    HtmlAttributeValueData('all'),
    HtmlAttributeValueData('additions text'),
  ]),
  HtmlValueSetData('sort', <HtmlAttributeValueData>[
    HtmlAttributeValueData('ascending'),
    HtmlAttributeValueData('descending'),
    HtmlAttributeValueData('none'),
    HtmlAttributeValueData('other'),
  ]),
  HtmlValueSetData('roles', <HtmlAttributeValueData>[
    HtmlAttributeValueData('alert'),
    HtmlAttributeValueData('alertdialog'),
    HtmlAttributeValueData('button'),
    HtmlAttributeValueData('checkbox'),
    HtmlAttributeValueData('dialog'),
    HtmlAttributeValueData('gridcell'),
    HtmlAttributeValueData('link'),
    HtmlAttributeValueData('log'),
    HtmlAttributeValueData('marquee'),
    HtmlAttributeValueData('menuitem'),
    HtmlAttributeValueData('menuitemcheckbox'),
    HtmlAttributeValueData('menuitemradio'),
    HtmlAttributeValueData('option'),
    HtmlAttributeValueData('progressbar'),
    HtmlAttributeValueData('radio'),
    HtmlAttributeValueData('scrollbar'),
    HtmlAttributeValueData('searchbox'),
    HtmlAttributeValueData('slider'),
    HtmlAttributeValueData('spinbutton'),
    HtmlAttributeValueData('status'),
    HtmlAttributeValueData('switch'),
    HtmlAttributeValueData('tab'),
    HtmlAttributeValueData('tabpanel'),
    HtmlAttributeValueData('textbox'),
    HtmlAttributeValueData('timer'),
    HtmlAttributeValueData('tooltip'),
    HtmlAttributeValueData('treeitem'),
    HtmlAttributeValueData('combobox'),
    HtmlAttributeValueData('grid'),
    HtmlAttributeValueData('listbox'),
    HtmlAttributeValueData('menu'),
    HtmlAttributeValueData('menubar'),
    HtmlAttributeValueData('radiogroup'),
    HtmlAttributeValueData('tablist'),
    HtmlAttributeValueData('tree'),
    HtmlAttributeValueData('treegrid'),
    HtmlAttributeValueData('application'),
    HtmlAttributeValueData('article'),
    HtmlAttributeValueData('cell'),
    HtmlAttributeValueData('columnheader'),
    HtmlAttributeValueData('definition'),
    HtmlAttributeValueData('directory'),
    HtmlAttributeValueData('document'),
    HtmlAttributeValueData('feed'),
    HtmlAttributeValueData('figure'),
    HtmlAttributeValueData('group'),
    HtmlAttributeValueData('heading'),
    HtmlAttributeValueData('img'),
    HtmlAttributeValueData('list'),
    HtmlAttributeValueData('listitem'),
    HtmlAttributeValueData('math'),
    HtmlAttributeValueData('none'),
    HtmlAttributeValueData('note'),
    HtmlAttributeValueData('presentation'),
    HtmlAttributeValueData('region'),
    HtmlAttributeValueData('row'),
    HtmlAttributeValueData('rowgroup'),
    HtmlAttributeValueData('rowheader'),
    HtmlAttributeValueData('separator'),
    HtmlAttributeValueData('table'),
    HtmlAttributeValueData('term'),
    HtmlAttributeValueData('text'),
    HtmlAttributeValueData('toolbar'),
    HtmlAttributeValueData('banner'),
    HtmlAttributeValueData('complementary'),
    HtmlAttributeValueData('contentinfo'),
    HtmlAttributeValueData('form'),
    HtmlAttributeValueData('main'),
    HtmlAttributeValueData('navigation'),
    HtmlAttributeValueData('region'),
    HtmlAttributeValueData('search'),
    HtmlAttributeValueData('doc-abstract'),
    HtmlAttributeValueData('doc-acknowledgments'),
    HtmlAttributeValueData('doc-afterword'),
    HtmlAttributeValueData('doc-appendix'),
    HtmlAttributeValueData('doc-backlink'),
    HtmlAttributeValueData('doc-biblioentry'),
    HtmlAttributeValueData('doc-bibliography'),
    HtmlAttributeValueData('doc-biblioref'),
    HtmlAttributeValueData('doc-chapter'),
    HtmlAttributeValueData('doc-colophon'),
    HtmlAttributeValueData('doc-conclusion'),
    HtmlAttributeValueData('doc-cover'),
    HtmlAttributeValueData('doc-credit'),
    HtmlAttributeValueData('doc-credits'),
    HtmlAttributeValueData('doc-dedication'),
    HtmlAttributeValueData('doc-endnote'),
    HtmlAttributeValueData('doc-endnotes'),
    HtmlAttributeValueData('doc-epigraph'),
    HtmlAttributeValueData('doc-epilogue'),
    HtmlAttributeValueData('doc-errata'),
    HtmlAttributeValueData('doc-example'),
    HtmlAttributeValueData('doc-footnote'),
    HtmlAttributeValueData('doc-foreword'),
    HtmlAttributeValueData('doc-glossary'),
    HtmlAttributeValueData('doc-glossref'),
    HtmlAttributeValueData('doc-index'),
    HtmlAttributeValueData('doc-introduction'),
    HtmlAttributeValueData('doc-noteref'),
    HtmlAttributeValueData('doc-notice'),
    HtmlAttributeValueData('doc-pagebreak'),
    HtmlAttributeValueData('doc-pagelist'),
    HtmlAttributeValueData('doc-part'),
    HtmlAttributeValueData('doc-preface'),
    HtmlAttributeValueData('doc-prologue'),
    HtmlAttributeValueData('doc-pullquote'),
    HtmlAttributeValueData('doc-qna'),
    HtmlAttributeValueData('doc-subtitle'),
    HtmlAttributeValueData('doc-tip'),
    HtmlAttributeValueData('doc-toc'),
  ]),
  HtmlValueSetData('metanames', <HtmlAttributeValueData>[
    HtmlAttributeValueData('application-name'),
    HtmlAttributeValueData('author'),
    HtmlAttributeValueData('description'),
    HtmlAttributeValueData('format-detection'),
    HtmlAttributeValueData('generator'),
    HtmlAttributeValueData('keywords'),
    HtmlAttributeValueData('publisher'),
    HtmlAttributeValueData('referrer'),
    HtmlAttributeValueData('robots'),
    HtmlAttributeValueData('theme-color'),
    HtmlAttributeValueData('viewport'),
  ]),
  HtmlValueSetData('haspopup', <HtmlAttributeValueData>[
    HtmlAttributeValueData('false',
      description: HtmlMarkupContent(
        'markdown',
        '(default) Indicates the element does not have a popup.',
      ),
    ),
    HtmlAttributeValueData('true',
      description: HtmlMarkupContent(
        'markdown',
        'Indicates the popup is a menu.',
      ),
    ),
    HtmlAttributeValueData('menu',
      description: HtmlMarkupContent(
        'markdown',
        'Indicates the popup is a menu.',
      ),
    ),
    HtmlAttributeValueData('listbox',
      description: HtmlMarkupContent(
        'markdown',
        'Indicates the popup is a listbox.',
      ),
    ),
    HtmlAttributeValueData('tree',
      description: HtmlMarkupContent(
        'markdown',
        'Indicates the popup is a tree.',
      ),
    ),
    HtmlAttributeValueData('grid',
      description: HtmlMarkupContent(
        'markdown',
        'Indicates the popup is a grid.',
      ),
    ),
    HtmlAttributeValueData('dialog',
      description: HtmlMarkupContent(
        'markdown',
        'Indicates the popup is a dialog.',
      ),
    ),
  ]),
  HtmlValueSetData('decoding', <HtmlAttributeValueData>[
    HtmlAttributeValueData('sync'),
    HtmlAttributeValueData('async'),
    HtmlAttributeValueData('auto'),
  ]),
  HtmlValueSetData('loading', <HtmlAttributeValueData>[
    HtmlAttributeValueData('eager',
      description: HtmlMarkupContent(
        'markdown',
        'Loads the image immediately, regardless of whether or not the image is c'
          'urrently within the visible viewport (this is the default value).',
      ),
    ),
    HtmlAttributeValueData('lazy',
      description: HtmlMarkupContent(
        'markdown',
        'Defers loading the image until it reaches a calculated distance from the'
          ' viewport, as defined by the browser. The intent is to avoid the network'
          ' and storage bandwidth needed to handle the image until it\'s reasonably'
          ' certain that it will be needed. This generally improves the performance'
          ' of the content in most typical use cases.',
      ),
    ),
  ]),
  HtmlValueSetData('referrerpolicy', <HtmlAttributeValueData>[
    HtmlAttributeValueData('no-referrer'),
    HtmlAttributeValueData('no-referrer-when-downgrade'),
    HtmlAttributeValueData('origin'),
    HtmlAttributeValueData('origin-when-cross-origin'),
    HtmlAttributeValueData('same-origin'),
    HtmlAttributeValueData('strict-origin'),
    HtmlAttributeValueData('strict-origin-when-cross-origin'),
    HtmlAttributeValueData('unsafe-url'),
  ]),
];

/// `htmlEntities.entities` entries that end with `;` (upstream key order;
/// completion proposals iterate the table in this order).
const List<HtmlEntityData> htmlEntities = <HtmlEntityData>[
  HtmlEntityData('Aacute;', 'Á'),
  HtmlEntityData('aacute;', 'á'),
  HtmlEntityData('Abreve;', 'Ă'),
  HtmlEntityData('abreve;', 'ă'),
  HtmlEntityData('ac;', '∾'),
  HtmlEntityData('acd;', '∿'),
  HtmlEntityData('acE;', '∾̳'),
  HtmlEntityData('Acirc;', 'Â'),
  HtmlEntityData('acirc;', 'â'),
  HtmlEntityData('acute;', '´'),
  HtmlEntityData('Acy;', 'А'),
  HtmlEntityData('acy;', 'а'),
  HtmlEntityData('AElig;', 'Æ'),
  HtmlEntityData('aelig;', 'æ'),
  HtmlEntityData('af;', '⁡'),
  HtmlEntityData('Afr;', '𝔄'),
  HtmlEntityData('afr;', '𝔞'),
  HtmlEntityData('Agrave;', 'À'),
  HtmlEntityData('agrave;', 'à'),
  HtmlEntityData('alefsym;', 'ℵ'),
  HtmlEntityData('aleph;', 'ℵ'),
  HtmlEntityData('Alpha;', 'Α'),
  HtmlEntityData('alpha;', 'α'),
  HtmlEntityData('Amacr;', 'Ā'),
  HtmlEntityData('amacr;', 'ā'),
  HtmlEntityData('amalg;', '⨿'),
  HtmlEntityData('AMP;', '&'),
  HtmlEntityData('amp;', '&'),
  HtmlEntityData('And;', '⩓'),
  HtmlEntityData('and;', '∧'),
  HtmlEntityData('andand;', '⩕'),
  HtmlEntityData('andd;', '⩜'),
  HtmlEntityData('andslope;', '⩘'),
  HtmlEntityData('andv;', '⩚'),
  HtmlEntityData('ang;', '∠'),
  HtmlEntityData('ange;', '⦤'),
  HtmlEntityData('angle;', '∠'),
  HtmlEntityData('angmsd;', '∡'),
  HtmlEntityData('angmsdaa;', '⦨'),
  HtmlEntityData('angmsdab;', '⦩'),
  HtmlEntityData('angmsdac;', '⦪'),
  HtmlEntityData('angmsdad;', '⦫'),
  HtmlEntityData('angmsdae;', '⦬'),
  HtmlEntityData('angmsdaf;', '⦭'),
  HtmlEntityData('angmsdag;', '⦮'),
  HtmlEntityData('angmsdah;', '⦯'),
  HtmlEntityData('angrt;', '∟'),
  HtmlEntityData('angrtvb;', '⊾'),
  HtmlEntityData('angrtvbd;', '⦝'),
  HtmlEntityData('angsph;', '∢'),
  HtmlEntityData('angst;', 'Å'),
  HtmlEntityData('angzarr;', '⍼'),
  HtmlEntityData('Aogon;', 'Ą'),
  HtmlEntityData('aogon;', 'ą'),
  HtmlEntityData('Aopf;', '𝔸'),
  HtmlEntityData('aopf;', '𝕒'),
  HtmlEntityData('ap;', '≈'),
  HtmlEntityData('apacir;', '⩯'),
  HtmlEntityData('apE;', '⩰'),
  HtmlEntityData('ape;', '≊'),
  HtmlEntityData('apid;', '≋'),
  HtmlEntityData('apos;', '\''),
  HtmlEntityData('ApplyFunction;', '⁡'),
  HtmlEntityData('approx;', '≈'),
  HtmlEntityData('approxeq;', '≊'),
  HtmlEntityData('Aring;', 'Å'),
  HtmlEntityData('aring;', 'å'),
  HtmlEntityData('Ascr;', '𝒜'),
  HtmlEntityData('ascr;', '𝒶'),
  HtmlEntityData('Assign;', '≔'),
  HtmlEntityData('ast;', '*'),
  HtmlEntityData('asymp;', '≈'),
  HtmlEntityData('asympeq;', '≍'),
  HtmlEntityData('Atilde;', 'Ã'),
  HtmlEntityData('atilde;', 'ã'),
  HtmlEntityData('Auml;', 'Ä'),
  HtmlEntityData('auml;', 'ä'),
  HtmlEntityData('awconint;', '∳'),
  HtmlEntityData('awint;', '⨑'),
  HtmlEntityData('backcong;', '≌'),
  HtmlEntityData('backepsilon;', '϶'),
  HtmlEntityData('backprime;', '‵'),
  HtmlEntityData('backsim;', '∽'),
  HtmlEntityData('backsimeq;', '⋍'),
  HtmlEntityData('Backslash;', '∖'),
  HtmlEntityData('Barv;', '⫧'),
  HtmlEntityData('barvee;', '⊽'),
  HtmlEntityData('Barwed;', '⌆'),
  HtmlEntityData('barwed;', '⌅'),
  HtmlEntityData('barwedge;', '⌅'),
  HtmlEntityData('bbrk;', '⎵'),
  HtmlEntityData('bbrktbrk;', '⎶'),
  HtmlEntityData('bcong;', '≌'),
  HtmlEntityData('Bcy;', 'Б'),
  HtmlEntityData('bcy;', 'б'),
  HtmlEntityData('bdquo;', '„'),
  HtmlEntityData('becaus;', '∵'),
  HtmlEntityData('Because;', '∵'),
  HtmlEntityData('because;', '∵'),
  HtmlEntityData('bemptyv;', '⦰'),
  HtmlEntityData('bepsi;', '϶'),
  HtmlEntityData('bernou;', 'ℬ'),
  HtmlEntityData('Bernoullis;', 'ℬ'),
  HtmlEntityData('Beta;', 'Β'),
  HtmlEntityData('beta;', 'β'),
  HtmlEntityData('beth;', 'ℶ'),
  HtmlEntityData('between;', '≬'),
  HtmlEntityData('Bfr;', '𝔅'),
  HtmlEntityData('bfr;', '𝔟'),
  HtmlEntityData('bigcap;', '⋂'),
  HtmlEntityData('bigcirc;', '◯'),
  HtmlEntityData('bigcup;', '⋃'),
  HtmlEntityData('bigodot;', '⨀'),
  HtmlEntityData('bigoplus;', '⨁'),
  HtmlEntityData('bigotimes;', '⨂'),
  HtmlEntityData('bigsqcup;', '⨆'),
  HtmlEntityData('bigstar;', '★'),
  HtmlEntityData('bigtriangledown;', '▽'),
  HtmlEntityData('bigtriangleup;', '△'),
  HtmlEntityData('biguplus;', '⨄'),
  HtmlEntityData('bigvee;', '⋁'),
  HtmlEntityData('bigwedge;', '⋀'),
  HtmlEntityData('bkarow;', '⤍'),
  HtmlEntityData('blacklozenge;', '⧫'),
  HtmlEntityData('blacksquare;', '▪'),
  HtmlEntityData('blacktriangle;', '▴'),
  HtmlEntityData('blacktriangledown;', '▾'),
  HtmlEntityData('blacktriangleleft;', '◂'),
  HtmlEntityData('blacktriangleright;', '▸'),
  HtmlEntityData('blank;', '␣'),
  HtmlEntityData('blk12;', '▒'),
  HtmlEntityData('blk14;', '░'),
  HtmlEntityData('blk34;', '▓'),
  HtmlEntityData('block;', '█'),
  HtmlEntityData('bne;', '=⃥'),
  HtmlEntityData('bnequiv;', '≡⃥'),
  HtmlEntityData('bNot;', '⫭'),
  HtmlEntityData('bnot;', '⌐'),
  HtmlEntityData('Bopf;', '𝔹'),
  HtmlEntityData('bopf;', '𝕓'),
  HtmlEntityData('bot;', '⊥'),
  HtmlEntityData('bottom;', '⊥'),
  HtmlEntityData('bowtie;', '⋈'),
  HtmlEntityData('boxbox;', '⧉'),
  HtmlEntityData('boxDL;', '╗'),
  HtmlEntityData('boxDl;', '╖'),
  HtmlEntityData('boxdL;', '╕'),
  HtmlEntityData('boxdl;', '┐'),
  HtmlEntityData('boxDR;', '╔'),
  HtmlEntityData('boxDr;', '╓'),
  HtmlEntityData('boxdR;', '╒'),
  HtmlEntityData('boxdr;', '┌'),
  HtmlEntityData('boxH;', '═'),
  HtmlEntityData('boxh;', '─'),
  HtmlEntityData('boxHD;', '╦'),
  HtmlEntityData('boxHd;', '╤'),
  HtmlEntityData('boxhD;', '╥'),
  HtmlEntityData('boxhd;', '┬'),
  HtmlEntityData('boxHU;', '╩'),
  HtmlEntityData('boxHu;', '╧'),
  HtmlEntityData('boxhU;', '╨'),
  HtmlEntityData('boxhu;', '┴'),
  HtmlEntityData('boxminus;', '⊟'),
  HtmlEntityData('boxplus;', '⊞'),
  HtmlEntityData('boxtimes;', '⊠'),
  HtmlEntityData('boxUL;', '╝'),
  HtmlEntityData('boxUl;', '╜'),
  HtmlEntityData('boxuL;', '╛'),
  HtmlEntityData('boxul;', '┘'),
  HtmlEntityData('boxUR;', '╚'),
  HtmlEntityData('boxUr;', '╙'),
  HtmlEntityData('boxuR;', '╘'),
  HtmlEntityData('boxur;', '└'),
  HtmlEntityData('boxV;', '║'),
  HtmlEntityData('boxv;', '│'),
  HtmlEntityData('boxVH;', '╬'),
  HtmlEntityData('boxVh;', '╫'),
  HtmlEntityData('boxvH;', '╪'),
  HtmlEntityData('boxvh;', '┼'),
  HtmlEntityData('boxVL;', '╣'),
  HtmlEntityData('boxVl;', '╢'),
  HtmlEntityData('boxvL;', '╡'),
  HtmlEntityData('boxvl;', '┤'),
  HtmlEntityData('boxVR;', '╠'),
  HtmlEntityData('boxVr;', '╟'),
  HtmlEntityData('boxvR;', '╞'),
  HtmlEntityData('boxvr;', '├'),
  HtmlEntityData('bprime;', '‵'),
  HtmlEntityData('Breve;', '˘'),
  HtmlEntityData('breve;', '˘'),
  HtmlEntityData('brvbar;', '¦'),
  HtmlEntityData('Bscr;', 'ℬ'),
  HtmlEntityData('bscr;', '𝒷'),
  HtmlEntityData('bsemi;', '⁏'),
  HtmlEntityData('bsim;', '∽'),
  HtmlEntityData('bsime;', '⋍'),
  HtmlEntityData('bsol;', '\\'),
  HtmlEntityData('bsolb;', '⧅'),
  HtmlEntityData('bsolhsub;', '⟈'),
  HtmlEntityData('bull;', '•'),
  HtmlEntityData('bullet;', '•'),
  HtmlEntityData('bump;', '≎'),
  HtmlEntityData('bumpE;', '⪮'),
  HtmlEntityData('bumpe;', '≏'),
  HtmlEntityData('Bumpeq;', '≎'),
  HtmlEntityData('bumpeq;', '≏'),
  HtmlEntityData('Cacute;', 'Ć'),
  HtmlEntityData('cacute;', 'ć'),
  HtmlEntityData('Cap;', '⋒'),
  HtmlEntityData('cap;', '∩'),
  HtmlEntityData('capand;', '⩄'),
  HtmlEntityData('capbrcup;', '⩉'),
  HtmlEntityData('capcap;', '⩋'),
  HtmlEntityData('capcup;', '⩇'),
  HtmlEntityData('capdot;', '⩀'),
  HtmlEntityData('CapitalDifferentialD;', 'ⅅ'),
  HtmlEntityData('caps;', '∩︀'),
  HtmlEntityData('caret;', '⁁'),
  HtmlEntityData('caron;', 'ˇ'),
  HtmlEntityData('Cayleys;', 'ℭ'),
  HtmlEntityData('ccaps;', '⩍'),
  HtmlEntityData('Ccaron;', 'Č'),
  HtmlEntityData('ccaron;', 'č'),
  HtmlEntityData('Ccedil;', 'Ç'),
  HtmlEntityData('ccedil;', 'ç'),
  HtmlEntityData('Ccirc;', 'Ĉ'),
  HtmlEntityData('ccirc;', 'ĉ'),
  HtmlEntityData('Cconint;', '∰'),
  HtmlEntityData('ccups;', '⩌'),
  HtmlEntityData('ccupssm;', '⩐'),
  HtmlEntityData('Cdot;', 'Ċ'),
  HtmlEntityData('cdot;', 'ċ'),
  HtmlEntityData('cedil;', '¸'),
  HtmlEntityData('Cedilla;', '¸'),
  HtmlEntityData('cemptyv;', '⦲'),
  HtmlEntityData('cent;', '¢'),
  HtmlEntityData('CenterDot;', '·'),
  HtmlEntityData('centerdot;', '·'),
  HtmlEntityData('Cfr;', 'ℭ'),
  HtmlEntityData('cfr;', '𝔠'),
  HtmlEntityData('CHcy;', 'Ч'),
  HtmlEntityData('chcy;', 'ч'),
  HtmlEntityData('check;', '✓'),
  HtmlEntityData('checkmark;', '✓'),
  HtmlEntityData('Chi;', 'Χ'),
  HtmlEntityData('chi;', 'χ'),
  HtmlEntityData('cir;', '○'),
  HtmlEntityData('circ;', 'ˆ'),
  HtmlEntityData('circeq;', '≗'),
  HtmlEntityData('circlearrowleft;', '↺'),
  HtmlEntityData('circlearrowright;', '↻'),
  HtmlEntityData('circledast;', '⊛'),
  HtmlEntityData('circledcirc;', '⊚'),
  HtmlEntityData('circleddash;', '⊝'),
  HtmlEntityData('CircleDot;', '⊙'),
  HtmlEntityData('circledR;', '®'),
  HtmlEntityData('circledS;', 'Ⓢ'),
  HtmlEntityData('CircleMinus;', '⊖'),
  HtmlEntityData('CirclePlus;', '⊕'),
  HtmlEntityData('CircleTimes;', '⊗'),
  HtmlEntityData('cirE;', '⧃'),
  HtmlEntityData('cire;', '≗'),
  HtmlEntityData('cirfnint;', '⨐'),
  HtmlEntityData('cirmid;', '⫯'),
  HtmlEntityData('cirscir;', '⧂'),
  HtmlEntityData('ClockwiseContourIntegral;', '∲'),
  HtmlEntityData('CloseCurlyDoubleQuote;', '”'),
  HtmlEntityData('CloseCurlyQuote;', '’'),
  HtmlEntityData('clubs;', '♣'),
  HtmlEntityData('clubsuit;', '♣'),
  HtmlEntityData('Colon;', '∷'),
  HtmlEntityData('colon;', ':'),
  HtmlEntityData('Colone;', '⩴'),
  HtmlEntityData('colone;', '≔'),
  HtmlEntityData('coloneq;', '≔'),
  HtmlEntityData('comma;', ','),
  HtmlEntityData('commat;', '@'),
  HtmlEntityData('comp;', '∁'),
  HtmlEntityData('compfn;', '∘'),
  HtmlEntityData('complement;', '∁'),
  HtmlEntityData('complexes;', 'ℂ'),
  HtmlEntityData('cong;', '≅'),
  HtmlEntityData('congdot;', '⩭'),
  HtmlEntityData('Congruent;', '≡'),
  HtmlEntityData('Conint;', '∯'),
  HtmlEntityData('conint;', '∮'),
  HtmlEntityData('ContourIntegral;', '∮'),
  HtmlEntityData('Copf;', 'ℂ'),
  HtmlEntityData('copf;', '𝕔'),
  HtmlEntityData('coprod;', '∐'),
  HtmlEntityData('Coproduct;', '∐'),
  HtmlEntityData('COPY;', '©'),
  HtmlEntityData('copy;', '©'),
  HtmlEntityData('copysr;', '℗'),
  HtmlEntityData('CounterClockwiseContourIntegral;', '∳'),
  HtmlEntityData('crarr;', '↵'),
  HtmlEntityData('Cross;', '⨯'),
  HtmlEntityData('cross;', '✗'),
  HtmlEntityData('Cscr;', '𝒞'),
  HtmlEntityData('cscr;', '𝒸'),
  HtmlEntityData('csub;', '⫏'),
  HtmlEntityData('csube;', '⫑'),
  HtmlEntityData('csup;', '⫐'),
  HtmlEntityData('csupe;', '⫒'),
  HtmlEntityData('ctdot;', '⋯'),
  HtmlEntityData('cudarrl;', '⤸'),
  HtmlEntityData('cudarrr;', '⤵'),
  HtmlEntityData('cuepr;', '⋞'),
  HtmlEntityData('cuesc;', '⋟'),
  HtmlEntityData('cularr;', '↶'),
  HtmlEntityData('cularrp;', '⤽'),
  HtmlEntityData('Cup;', '⋓'),
  HtmlEntityData('cup;', '∪'),
  HtmlEntityData('cupbrcap;', '⩈'),
  HtmlEntityData('CupCap;', '≍'),
  HtmlEntityData('cupcap;', '⩆'),
  HtmlEntityData('cupcup;', '⩊'),
  HtmlEntityData('cupdot;', '⊍'),
  HtmlEntityData('cupor;', '⩅'),
  HtmlEntityData('cups;', '∪︀'),
  HtmlEntityData('curarr;', '↷'),
  HtmlEntityData('curarrm;', '⤼'),
  HtmlEntityData('curlyeqprec;', '⋞'),
  HtmlEntityData('curlyeqsucc;', '⋟'),
  HtmlEntityData('curlyvee;', '⋎'),
  HtmlEntityData('curlywedge;', '⋏'),
  HtmlEntityData('curren;', '¤'),
  HtmlEntityData('curvearrowleft;', '↶'),
  HtmlEntityData('curvearrowright;', '↷'),
  HtmlEntityData('cuvee;', '⋎'),
  HtmlEntityData('cuwed;', '⋏'),
  HtmlEntityData('cwconint;', '∲'),
  HtmlEntityData('cwint;', '∱'),
  HtmlEntityData('cylcty;', '⌭'),
  HtmlEntityData('Dagger;', '‡'),
  HtmlEntityData('dagger;', '†'),
  HtmlEntityData('daleth;', 'ℸ'),
  HtmlEntityData('Darr;', '↡'),
  HtmlEntityData('dArr;', '⇓'),
  HtmlEntityData('darr;', '↓'),
  HtmlEntityData('dash;', '‐'),
  HtmlEntityData('Dashv;', '⫤'),
  HtmlEntityData('dashv;', '⊣'),
  HtmlEntityData('dbkarow;', '⤏'),
  HtmlEntityData('dblac;', '˝'),
  HtmlEntityData('Dcaron;', 'Ď'),
  HtmlEntityData('dcaron;', 'ď'),
  HtmlEntityData('Dcy;', 'Д'),
  HtmlEntityData('dcy;', 'д'),
  HtmlEntityData('DD;', 'ⅅ'),
  HtmlEntityData('dd;', 'ⅆ'),
  HtmlEntityData('ddagger;', '‡'),
  HtmlEntityData('ddarr;', '⇊'),
  HtmlEntityData('DDotrahd;', '⤑'),
  HtmlEntityData('ddotseq;', '⩷'),
  HtmlEntityData('deg;', '°'),
  HtmlEntityData('Del;', '∇'),
  HtmlEntityData('Delta;', 'Δ'),
  HtmlEntityData('delta;', 'δ'),
  HtmlEntityData('demptyv;', '⦱'),
  HtmlEntityData('dfisht;', '⥿'),
  HtmlEntityData('Dfr;', '𝔇'),
  HtmlEntityData('dfr;', '𝔡'),
  HtmlEntityData('dHar;', '⥥'),
  HtmlEntityData('dharl;', '⇃'),
  HtmlEntityData('dharr;', '⇂'),
  HtmlEntityData('DiacriticalAcute;', '´'),
  HtmlEntityData('DiacriticalDot;', '˙'),
  HtmlEntityData('DiacriticalDoubleAcute;', '˝'),
  HtmlEntityData('DiacriticalGrave;', '`'),
  HtmlEntityData('DiacriticalTilde;', '˜'),
  HtmlEntityData('diam;', '⋄'),
  HtmlEntityData('Diamond;', '⋄'),
  HtmlEntityData('diamond;', '⋄'),
  HtmlEntityData('diamondsuit;', '♦'),
  HtmlEntityData('diams;', '♦'),
  HtmlEntityData('die;', '¨'),
  HtmlEntityData('DifferentialD;', 'ⅆ'),
  HtmlEntityData('digamma;', 'ϝ'),
  HtmlEntityData('disin;', '⋲'),
  HtmlEntityData('div;', '÷'),
  HtmlEntityData('divide;', '÷'),
  HtmlEntityData('divideontimes;', '⋇'),
  HtmlEntityData('divonx;', '⋇'),
  HtmlEntityData('DJcy;', 'Ђ'),
  HtmlEntityData('djcy;', 'ђ'),
  HtmlEntityData('dlcorn;', '⌞'),
  HtmlEntityData('dlcrop;', '⌍'),
  HtmlEntityData('dollar;', '\$'),
  HtmlEntityData('Dopf;', '𝔻'),
  HtmlEntityData('dopf;', '𝕕'),
  HtmlEntityData('Dot;', '¨'),
  HtmlEntityData('dot;', '˙'),
  HtmlEntityData('DotDot;', '⃜'),
  HtmlEntityData('doteq;', '≐'),
  HtmlEntityData('doteqdot;', '≑'),
  HtmlEntityData('DotEqual;', '≐'),
  HtmlEntityData('dotminus;', '∸'),
  HtmlEntityData('dotplus;', '∔'),
  HtmlEntityData('dotsquare;', '⊡'),
  HtmlEntityData('doublebarwedge;', '⌆'),
  HtmlEntityData('DoubleContourIntegral;', '∯'),
  HtmlEntityData('DoubleDot;', '¨'),
  HtmlEntityData('DoubleDownArrow;', '⇓'),
  HtmlEntityData('DoubleLeftArrow;', '⇐'),
  HtmlEntityData('DoubleLeftRightArrow;', '⇔'),
  HtmlEntityData('DoubleLeftTee;', '⫤'),
  HtmlEntityData('DoubleLongLeftArrow;', '⟸'),
  HtmlEntityData('DoubleLongLeftRightArrow;', '⟺'),
  HtmlEntityData('DoubleLongRightArrow;', '⟹'),
  HtmlEntityData('DoubleRightArrow;', '⇒'),
  HtmlEntityData('DoubleRightTee;', '⊨'),
  HtmlEntityData('DoubleUpArrow;', '⇑'),
  HtmlEntityData('DoubleUpDownArrow;', '⇕'),
  HtmlEntityData('DoubleVerticalBar;', '∥'),
  HtmlEntityData('DownArrow;', '↓'),
  HtmlEntityData('Downarrow;', '⇓'),
  HtmlEntityData('downarrow;', '↓'),
  HtmlEntityData('DownArrowBar;', '⤓'),
  HtmlEntityData('DownArrowUpArrow;', '⇵'),
  HtmlEntityData('DownBreve;', '̑'),
  HtmlEntityData('downdownarrows;', '⇊'),
  HtmlEntityData('downharpoonleft;', '⇃'),
  HtmlEntityData('downharpoonright;', '⇂'),
  HtmlEntityData('DownLeftRightVector;', '⥐'),
  HtmlEntityData('DownLeftTeeVector;', '⥞'),
  HtmlEntityData('DownLeftVector;', '↽'),
  HtmlEntityData('DownLeftVectorBar;', '⥖'),
  HtmlEntityData('DownRightTeeVector;', '⥟'),
  HtmlEntityData('DownRightVector;', '⇁'),
  HtmlEntityData('DownRightVectorBar;', '⥗'),
  HtmlEntityData('DownTee;', '⊤'),
  HtmlEntityData('DownTeeArrow;', '↧'),
  HtmlEntityData('drbkarow;', '⤐'),
  HtmlEntityData('drcorn;', '⌟'),
  HtmlEntityData('drcrop;', '⌌'),
  HtmlEntityData('Dscr;', '𝒟'),
  HtmlEntityData('dscr;', '𝒹'),
  HtmlEntityData('DScy;', 'Ѕ'),
  HtmlEntityData('dscy;', 'ѕ'),
  HtmlEntityData('dsol;', '⧶'),
  HtmlEntityData('Dstrok;', 'Đ'),
  HtmlEntityData('dstrok;', 'đ'),
  HtmlEntityData('dtdot;', '⋱'),
  HtmlEntityData('dtri;', '▿'),
  HtmlEntityData('dtrif;', '▾'),
  HtmlEntityData('duarr;', '⇵'),
  HtmlEntityData('duhar;', '⥯'),
  HtmlEntityData('dwangle;', '⦦'),
  HtmlEntityData('DZcy;', 'Џ'),
  HtmlEntityData('dzcy;', 'џ'),
  HtmlEntityData('dzigrarr;', '⟿'),
  HtmlEntityData('Eacute;', 'É'),
  HtmlEntityData('eacute;', 'é'),
  HtmlEntityData('easter;', '⩮'),
  HtmlEntityData('Ecaron;', 'Ě'),
  HtmlEntityData('ecaron;', 'ě'),
  HtmlEntityData('ecir;', '≖'),
  HtmlEntityData('Ecirc;', 'Ê'),
  HtmlEntityData('ecirc;', 'ê'),
  HtmlEntityData('ecolon;', '≕'),
  HtmlEntityData('Ecy;', 'Э'),
  HtmlEntityData('ecy;', 'э'),
  HtmlEntityData('eDDot;', '⩷'),
  HtmlEntityData('Edot;', 'Ė'),
  HtmlEntityData('eDot;', '≑'),
  HtmlEntityData('edot;', 'ė'),
  HtmlEntityData('ee;', 'ⅇ'),
  HtmlEntityData('efDot;', '≒'),
  HtmlEntityData('Efr;', '𝔈'),
  HtmlEntityData('efr;', '𝔢'),
  HtmlEntityData('eg;', '⪚'),
  HtmlEntityData('Egrave;', 'È'),
  HtmlEntityData('egrave;', 'è'),
  HtmlEntityData('egs;', '⪖'),
  HtmlEntityData('egsdot;', '⪘'),
  HtmlEntityData('el;', '⪙'),
  HtmlEntityData('Element;', '∈'),
  HtmlEntityData('elinters;', '⏧'),
  HtmlEntityData('ell;', 'ℓ'),
  HtmlEntityData('els;', '⪕'),
  HtmlEntityData('elsdot;', '⪗'),
  HtmlEntityData('Emacr;', 'Ē'),
  HtmlEntityData('emacr;', 'ē'),
  HtmlEntityData('empty;', '∅'),
  HtmlEntityData('emptyset;', '∅'),
  HtmlEntityData('EmptySmallSquare;', '◻'),
  HtmlEntityData('emptyv;', '∅'),
  HtmlEntityData('EmptyVerySmallSquare;', '▫'),
  HtmlEntityData('emsp;', ' '),
  HtmlEntityData('emsp13;', ' '),
  HtmlEntityData('emsp14;', ' '),
  HtmlEntityData('ENG;', 'Ŋ'),
  HtmlEntityData('eng;', 'ŋ'),
  HtmlEntityData('ensp;', ' '),
  HtmlEntityData('Eogon;', 'Ę'),
  HtmlEntityData('eogon;', 'ę'),
  HtmlEntityData('Eopf;', '𝔼'),
  HtmlEntityData('eopf;', '𝕖'),
  HtmlEntityData('epar;', '⋕'),
  HtmlEntityData('eparsl;', '⧣'),
  HtmlEntityData('eplus;', '⩱'),
  HtmlEntityData('epsi;', 'ε'),
  HtmlEntityData('Epsilon;', 'Ε'),
  HtmlEntityData('epsilon;', 'ε'),
  HtmlEntityData('epsiv;', 'ϵ'),
  HtmlEntityData('eqcirc;', '≖'),
  HtmlEntityData('eqcolon;', '≕'),
  HtmlEntityData('eqsim;', '≂'),
  HtmlEntityData('eqslantgtr;', '⪖'),
  HtmlEntityData('eqslantless;', '⪕'),
  HtmlEntityData('Equal;', '⩵'),
  HtmlEntityData('equals;', '='),
  HtmlEntityData('EqualTilde;', '≂'),
  HtmlEntityData('equest;', '≟'),
  HtmlEntityData('Equilibrium;', '⇌'),
  HtmlEntityData('equiv;', '≡'),
  HtmlEntityData('equivDD;', '⩸'),
  HtmlEntityData('eqvparsl;', '⧥'),
  HtmlEntityData('erarr;', '⥱'),
  HtmlEntityData('erDot;', '≓'),
  HtmlEntityData('Escr;', 'ℰ'),
  HtmlEntityData('escr;', 'ℯ'),
  HtmlEntityData('esdot;', '≐'),
  HtmlEntityData('Esim;', '⩳'),
  HtmlEntityData('esim;', '≂'),
  HtmlEntityData('Eta;', 'Η'),
  HtmlEntityData('eta;', 'η'),
  HtmlEntityData('ETH;', 'Ð'),
  HtmlEntityData('eth;', 'ð'),
  HtmlEntityData('Euml;', 'Ë'),
  HtmlEntityData('euml;', 'ë'),
  HtmlEntityData('euro;', '€'),
  HtmlEntityData('excl;', '!'),
  HtmlEntityData('exist;', '∃'),
  HtmlEntityData('Exists;', '∃'),
  HtmlEntityData('expectation;', 'ℰ'),
  HtmlEntityData('ExponentialE;', 'ⅇ'),
  HtmlEntityData('exponentiale;', 'ⅇ'),
  HtmlEntityData('fallingdotseq;', '≒'),
  HtmlEntityData('Fcy;', 'Ф'),
  HtmlEntityData('fcy;', 'ф'),
  HtmlEntityData('female;', '♀'),
  HtmlEntityData('ffilig;', 'ﬃ'),
  HtmlEntityData('fflig;', 'ﬀ'),
  HtmlEntityData('ffllig;', 'ﬄ'),
  HtmlEntityData('Ffr;', '𝔉'),
  HtmlEntityData('ffr;', '𝔣'),
  HtmlEntityData('filig;', 'ﬁ'),
  HtmlEntityData('FilledSmallSquare;', '◼'),
  HtmlEntityData('FilledVerySmallSquare;', '▪'),
  HtmlEntityData('fjlig;', 'fj'),
  HtmlEntityData('flat;', '♭'),
  HtmlEntityData('fllig;', 'ﬂ'),
  HtmlEntityData('fltns;', '▱'),
  HtmlEntityData('fnof;', 'ƒ'),
  HtmlEntityData('Fopf;', '𝔽'),
  HtmlEntityData('fopf;', '𝕗'),
  HtmlEntityData('ForAll;', '∀'),
  HtmlEntityData('forall;', '∀'),
  HtmlEntityData('fork;', '⋔'),
  HtmlEntityData('forkv;', '⫙'),
  HtmlEntityData('Fouriertrf;', 'ℱ'),
  HtmlEntityData('fpartint;', '⨍'),
  HtmlEntityData('frac12;', '½'),
  HtmlEntityData('frac13;', '⅓'),
  HtmlEntityData('frac14;', '¼'),
  HtmlEntityData('frac15;', '⅕'),
  HtmlEntityData('frac16;', '⅙'),
  HtmlEntityData('frac18;', '⅛'),
  HtmlEntityData('frac23;', '⅔'),
  HtmlEntityData('frac25;', '⅖'),
  HtmlEntityData('frac34;', '¾'),
  HtmlEntityData('frac35;', '⅗'),
  HtmlEntityData('frac38;', '⅜'),
  HtmlEntityData('frac45;', '⅘'),
  HtmlEntityData('frac56;', '⅚'),
  HtmlEntityData('frac58;', '⅝'),
  HtmlEntityData('frac78;', '⅞'),
  HtmlEntityData('frasl;', '⁄'),
  HtmlEntityData('frown;', '⌢'),
  HtmlEntityData('Fscr;', 'ℱ'),
  HtmlEntityData('fscr;', '𝒻'),
  HtmlEntityData('gacute;', 'ǵ'),
  HtmlEntityData('Gamma;', 'Γ'),
  HtmlEntityData('gamma;', 'γ'),
  HtmlEntityData('Gammad;', 'Ϝ'),
  HtmlEntityData('gammad;', 'ϝ'),
  HtmlEntityData('gap;', '⪆'),
  HtmlEntityData('Gbreve;', 'Ğ'),
  HtmlEntityData('gbreve;', 'ğ'),
  HtmlEntityData('Gcedil;', 'Ģ'),
  HtmlEntityData('Gcirc;', 'Ĝ'),
  HtmlEntityData('gcirc;', 'ĝ'),
  HtmlEntityData('Gcy;', 'Г'),
  HtmlEntityData('gcy;', 'г'),
  HtmlEntityData('Gdot;', 'Ġ'),
  HtmlEntityData('gdot;', 'ġ'),
  HtmlEntityData('gE;', '≧'),
  HtmlEntityData('ge;', '≥'),
  HtmlEntityData('gEl;', '⪌'),
  HtmlEntityData('gel;', '⋛'),
  HtmlEntityData('geq;', '≥'),
  HtmlEntityData('geqq;', '≧'),
  HtmlEntityData('geqslant;', '⩾'),
  HtmlEntityData('ges;', '⩾'),
  HtmlEntityData('gescc;', '⪩'),
  HtmlEntityData('gesdot;', '⪀'),
  HtmlEntityData('gesdoto;', '⪂'),
  HtmlEntityData('gesdotol;', '⪄'),
  HtmlEntityData('gesl;', '⋛︀'),
  HtmlEntityData('gesles;', '⪔'),
  HtmlEntityData('Gfr;', '𝔊'),
  HtmlEntityData('gfr;', '𝔤'),
  HtmlEntityData('Gg;', '⋙'),
  HtmlEntityData('gg;', '≫'),
  HtmlEntityData('ggg;', '⋙'),
  HtmlEntityData('gimel;', 'ℷ'),
  HtmlEntityData('GJcy;', 'Ѓ'),
  HtmlEntityData('gjcy;', 'ѓ'),
  HtmlEntityData('gl;', '≷'),
  HtmlEntityData('gla;', '⪥'),
  HtmlEntityData('glE;', '⪒'),
  HtmlEntityData('glj;', '⪤'),
  HtmlEntityData('gnap;', '⪊'),
  HtmlEntityData('gnapprox;', '⪊'),
  HtmlEntityData('gnE;', '≩'),
  HtmlEntityData('gne;', '⪈'),
  HtmlEntityData('gneq;', '⪈'),
  HtmlEntityData('gneqq;', '≩'),
  HtmlEntityData('gnsim;', '⋧'),
  HtmlEntityData('Gopf;', '𝔾'),
  HtmlEntityData('gopf;', '𝕘'),
  HtmlEntityData('grave;', '`'),
  HtmlEntityData('GreaterEqual;', '≥'),
  HtmlEntityData('GreaterEqualLess;', '⋛'),
  HtmlEntityData('GreaterFullEqual;', '≧'),
  HtmlEntityData('GreaterGreater;', '⪢'),
  HtmlEntityData('GreaterLess;', '≷'),
  HtmlEntityData('GreaterSlantEqual;', '⩾'),
  HtmlEntityData('GreaterTilde;', '≳'),
  HtmlEntityData('Gscr;', '𝒢'),
  HtmlEntityData('gscr;', 'ℊ'),
  HtmlEntityData('gsim;', '≳'),
  HtmlEntityData('gsime;', '⪎'),
  HtmlEntityData('gsiml;', '⪐'),
  HtmlEntityData('GT;', '>'),
  HtmlEntityData('Gt;', '≫'),
  HtmlEntityData('gt;', '>'),
  HtmlEntityData('gtcc;', '⪧'),
  HtmlEntityData('gtcir;', '⩺'),
  HtmlEntityData('gtdot;', '⋗'),
  HtmlEntityData('gtlPar;', '⦕'),
  HtmlEntityData('gtquest;', '⩼'),
  HtmlEntityData('gtrapprox;', '⪆'),
  HtmlEntityData('gtrarr;', '⥸'),
  HtmlEntityData('gtrdot;', '⋗'),
  HtmlEntityData('gtreqless;', '⋛'),
  HtmlEntityData('gtreqqless;', '⪌'),
  HtmlEntityData('gtrless;', '≷'),
  HtmlEntityData('gtrsim;', '≳'),
  HtmlEntityData('gvertneqq;', '≩︀'),
  HtmlEntityData('gvnE;', '≩︀'),
  HtmlEntityData('Hacek;', 'ˇ'),
  HtmlEntityData('hairsp;', ' '),
  HtmlEntityData('half;', '½'),
  HtmlEntityData('hamilt;', 'ℋ'),
  HtmlEntityData('HARDcy;', 'Ъ'),
  HtmlEntityData('hardcy;', 'ъ'),
  HtmlEntityData('hArr;', '⇔'),
  HtmlEntityData('harr;', '↔'),
  HtmlEntityData('harrcir;', '⥈'),
  HtmlEntityData('harrw;', '↭'),
  HtmlEntityData('Hat;', '^'),
  HtmlEntityData('hbar;', 'ℏ'),
  HtmlEntityData('Hcirc;', 'Ĥ'),
  HtmlEntityData('hcirc;', 'ĥ'),
  HtmlEntityData('hearts;', '♥'),
  HtmlEntityData('heartsuit;', '♥'),
  HtmlEntityData('hellip;', '…'),
  HtmlEntityData('hercon;', '⊹'),
  HtmlEntityData('Hfr;', 'ℌ'),
  HtmlEntityData('hfr;', '𝔥'),
  HtmlEntityData('HilbertSpace;', 'ℋ'),
  HtmlEntityData('hksearow;', '⤥'),
  HtmlEntityData('hkswarow;', '⤦'),
  HtmlEntityData('hoarr;', '⇿'),
  HtmlEntityData('homtht;', '∻'),
  HtmlEntityData('hookleftarrow;', '↩'),
  HtmlEntityData('hookrightarrow;', '↪'),
  HtmlEntityData('Hopf;', 'ℍ'),
  HtmlEntityData('hopf;', '𝕙'),
  HtmlEntityData('horbar;', '―'),
  HtmlEntityData('HorizontalLine;', '─'),
  HtmlEntityData('Hscr;', 'ℋ'),
  HtmlEntityData('hscr;', '𝒽'),
  HtmlEntityData('hslash;', 'ℏ'),
  HtmlEntityData('Hstrok;', 'Ħ'),
  HtmlEntityData('hstrok;', 'ħ'),
  HtmlEntityData('HumpDownHump;', '≎'),
  HtmlEntityData('HumpEqual;', '≏'),
  HtmlEntityData('hybull;', '⁃'),
  HtmlEntityData('hyphen;', '‐'),
  HtmlEntityData('Iacute;', 'Í'),
  HtmlEntityData('iacute;', 'í'),
  HtmlEntityData('ic;', '⁣'),
  HtmlEntityData('Icirc;', 'Î'),
  HtmlEntityData('icirc;', 'î'),
  HtmlEntityData('Icy;', 'И'),
  HtmlEntityData('icy;', 'и'),
  HtmlEntityData('Idot;', 'İ'),
  HtmlEntityData('IEcy;', 'Е'),
  HtmlEntityData('iecy;', 'е'),
  HtmlEntityData('iexcl;', '¡'),
  HtmlEntityData('iff;', '⇔'),
  HtmlEntityData('Ifr;', 'ℑ'),
  HtmlEntityData('ifr;', '𝔦'),
  HtmlEntityData('Igrave;', 'Ì'),
  HtmlEntityData('igrave;', 'ì'),
  HtmlEntityData('ii;', 'ⅈ'),
  HtmlEntityData('iiiint;', '⨌'),
  HtmlEntityData('iiint;', '∭'),
  HtmlEntityData('iinfin;', '⧜'),
  HtmlEntityData('iiota;', '℩'),
  HtmlEntityData('IJlig;', 'Ĳ'),
  HtmlEntityData('ijlig;', 'ĳ'),
  HtmlEntityData('Im;', 'ℑ'),
  HtmlEntityData('Imacr;', 'Ī'),
  HtmlEntityData('imacr;', 'ī'),
  HtmlEntityData('image;', 'ℑ'),
  HtmlEntityData('ImaginaryI;', 'ⅈ'),
  HtmlEntityData('imagline;', 'ℐ'),
  HtmlEntityData('imagpart;', 'ℑ'),
  HtmlEntityData('imath;', 'ı'),
  HtmlEntityData('imof;', '⊷'),
  HtmlEntityData('imped;', 'Ƶ'),
  HtmlEntityData('Implies;', '⇒'),
  HtmlEntityData('in;', '∈'),
  HtmlEntityData('incare;', '℅'),
  HtmlEntityData('infin;', '∞'),
  HtmlEntityData('infintie;', '⧝'),
  HtmlEntityData('inodot;', 'ı'),
  HtmlEntityData('Int;', '∬'),
  HtmlEntityData('int;', '∫'),
  HtmlEntityData('intcal;', '⊺'),
  HtmlEntityData('integers;', 'ℤ'),
  HtmlEntityData('Integral;', '∫'),
  HtmlEntityData('intercal;', '⊺'),
  HtmlEntityData('Intersection;', '⋂'),
  HtmlEntityData('intlarhk;', '⨗'),
  HtmlEntityData('intprod;', '⨼'),
  HtmlEntityData('InvisibleComma;', '⁣'),
  HtmlEntityData('InvisibleTimes;', '⁢'),
  HtmlEntityData('IOcy;', 'Ё'),
  HtmlEntityData('iocy;', 'ё'),
  HtmlEntityData('Iogon;', 'Į'),
  HtmlEntityData('iogon;', 'į'),
  HtmlEntityData('Iopf;', '𝕀'),
  HtmlEntityData('iopf;', '𝕚'),
  HtmlEntityData('Iota;', 'Ι'),
  HtmlEntityData('iota;', 'ι'),
  HtmlEntityData('iprod;', '⨼'),
  HtmlEntityData('iquest;', '¿'),
  HtmlEntityData('Iscr;', 'ℐ'),
  HtmlEntityData('iscr;', '𝒾'),
  HtmlEntityData('isin;', '∈'),
  HtmlEntityData('isindot;', '⋵'),
  HtmlEntityData('isinE;', '⋹'),
  HtmlEntityData('isins;', '⋴'),
  HtmlEntityData('isinsv;', '⋳'),
  HtmlEntityData('isinv;', '∈'),
  HtmlEntityData('it;', '⁢'),
  HtmlEntityData('Itilde;', 'Ĩ'),
  HtmlEntityData('itilde;', 'ĩ'),
  HtmlEntityData('Iukcy;', 'І'),
  HtmlEntityData('iukcy;', 'і'),
  HtmlEntityData('Iuml;', 'Ï'),
  HtmlEntityData('iuml;', 'ï'),
  HtmlEntityData('Jcirc;', 'Ĵ'),
  HtmlEntityData('jcirc;', 'ĵ'),
  HtmlEntityData('Jcy;', 'Й'),
  HtmlEntityData('jcy;', 'й'),
  HtmlEntityData('Jfr;', '𝔍'),
  HtmlEntityData('jfr;', '𝔧'),
  HtmlEntityData('jmath;', 'ȷ'),
  HtmlEntityData('Jopf;', '𝕁'),
  HtmlEntityData('jopf;', '𝕛'),
  HtmlEntityData('Jscr;', '𝒥'),
  HtmlEntityData('jscr;', '𝒿'),
  HtmlEntityData('Jsercy;', 'Ј'),
  HtmlEntityData('jsercy;', 'ј'),
  HtmlEntityData('Jukcy;', 'Є'),
  HtmlEntityData('jukcy;', 'є'),
  HtmlEntityData('Kappa;', 'Κ'),
  HtmlEntityData('kappa;', 'κ'),
  HtmlEntityData('kappav;', 'ϰ'),
  HtmlEntityData('Kcedil;', 'Ķ'),
  HtmlEntityData('kcedil;', 'ķ'),
  HtmlEntityData('Kcy;', 'К'),
  HtmlEntityData('kcy;', 'к'),
  HtmlEntityData('Kfr;', '𝔎'),
  HtmlEntityData('kfr;', '𝔨'),
  HtmlEntityData('kgreen;', 'ĸ'),
  HtmlEntityData('KHcy;', 'Х'),
  HtmlEntityData('khcy;', 'х'),
  HtmlEntityData('KJcy;', 'Ќ'),
  HtmlEntityData('kjcy;', 'ќ'),
  HtmlEntityData('Kopf;', '𝕂'),
  HtmlEntityData('kopf;', '𝕜'),
  HtmlEntityData('Kscr;', '𝒦'),
  HtmlEntityData('kscr;', '𝓀'),
  HtmlEntityData('lAarr;', '⇚'),
  HtmlEntityData('Lacute;', 'Ĺ'),
  HtmlEntityData('lacute;', 'ĺ'),
  HtmlEntityData('laemptyv;', '⦴'),
  HtmlEntityData('lagran;', 'ℒ'),
  HtmlEntityData('Lambda;', 'Λ'),
  HtmlEntityData('lambda;', 'λ'),
  HtmlEntityData('Lang;', '⟪'),
  HtmlEntityData('lang;', '⟨'),
  HtmlEntityData('langd;', '⦑'),
  HtmlEntityData('langle;', '⟨'),
  HtmlEntityData('lap;', '⪅'),
  HtmlEntityData('Laplacetrf;', 'ℒ'),
  HtmlEntityData('laquo;', '«'),
  HtmlEntityData('Larr;', '↞'),
  HtmlEntityData('lArr;', '⇐'),
  HtmlEntityData('larr;', '←'),
  HtmlEntityData('larrb;', '⇤'),
  HtmlEntityData('larrbfs;', '⤟'),
  HtmlEntityData('larrfs;', '⤝'),
  HtmlEntityData('larrhk;', '↩'),
  HtmlEntityData('larrlp;', '↫'),
  HtmlEntityData('larrpl;', '⤹'),
  HtmlEntityData('larrsim;', '⥳'),
  HtmlEntityData('larrtl;', '↢'),
  HtmlEntityData('lat;', '⪫'),
  HtmlEntityData('lAtail;', '⤛'),
  HtmlEntityData('latail;', '⤙'),
  HtmlEntityData('late;', '⪭'),
  HtmlEntityData('lates;', '⪭︀'),
  HtmlEntityData('lBarr;', '⤎'),
  HtmlEntityData('lbarr;', '⤌'),
  HtmlEntityData('lbbrk;', '❲'),
  HtmlEntityData('lbrace;', '{'),
  HtmlEntityData('lbrack;', '['),
  HtmlEntityData('lbrke;', '⦋'),
  HtmlEntityData('lbrksld;', '⦏'),
  HtmlEntityData('lbrkslu;', '⦍'),
  HtmlEntityData('Lcaron;', 'Ľ'),
  HtmlEntityData('lcaron;', 'ľ'),
  HtmlEntityData('Lcedil;', 'Ļ'),
  HtmlEntityData('lcedil;', 'ļ'),
  HtmlEntityData('lceil;', '⌈'),
  HtmlEntityData('lcub;', '{'),
  HtmlEntityData('Lcy;', 'Л'),
  HtmlEntityData('lcy;', 'л'),
  HtmlEntityData('ldca;', '⤶'),
  HtmlEntityData('ldquo;', '“'),
  HtmlEntityData('ldquor;', '„'),
  HtmlEntityData('ldrdhar;', '⥧'),
  HtmlEntityData('ldrushar;', '⥋'),
  HtmlEntityData('ldsh;', '↲'),
  HtmlEntityData('lE;', '≦'),
  HtmlEntityData('le;', '≤'),
  HtmlEntityData('LeftAngleBracket;', '⟨'),
  HtmlEntityData('LeftArrow;', '←'),
  HtmlEntityData('Leftarrow;', '⇐'),
  HtmlEntityData('leftarrow;', '←'),
  HtmlEntityData('LeftArrowBar;', '⇤'),
  HtmlEntityData('LeftArrowRightArrow;', '⇆'),
  HtmlEntityData('leftarrowtail;', '↢'),
  HtmlEntityData('LeftCeiling;', '⌈'),
  HtmlEntityData('LeftDoubleBracket;', '⟦'),
  HtmlEntityData('LeftDownTeeVector;', '⥡'),
  HtmlEntityData('LeftDownVector;', '⇃'),
  HtmlEntityData('LeftDownVectorBar;', '⥙'),
  HtmlEntityData('LeftFloor;', '⌊'),
  HtmlEntityData('leftharpoondown;', '↽'),
  HtmlEntityData('leftharpoonup;', '↼'),
  HtmlEntityData('leftleftarrows;', '⇇'),
  HtmlEntityData('LeftRightArrow;', '↔'),
  HtmlEntityData('Leftrightarrow;', '⇔'),
  HtmlEntityData('leftrightarrow;', '↔'),
  HtmlEntityData('leftrightarrows;', '⇆'),
  HtmlEntityData('leftrightharpoons;', '⇋'),
  HtmlEntityData('leftrightsquigarrow;', '↭'),
  HtmlEntityData('LeftRightVector;', '⥎'),
  HtmlEntityData('LeftTee;', '⊣'),
  HtmlEntityData('LeftTeeArrow;', '↤'),
  HtmlEntityData('LeftTeeVector;', '⥚'),
  HtmlEntityData('leftthreetimes;', '⋋'),
  HtmlEntityData('LeftTriangle;', '⊲'),
  HtmlEntityData('LeftTriangleBar;', '⧏'),
  HtmlEntityData('LeftTriangleEqual;', '⊴'),
  HtmlEntityData('LeftUpDownVector;', '⥑'),
  HtmlEntityData('LeftUpTeeVector;', '⥠'),
  HtmlEntityData('LeftUpVector;', '↿'),
  HtmlEntityData('LeftUpVectorBar;', '⥘'),
  HtmlEntityData('LeftVector;', '↼'),
  HtmlEntityData('LeftVectorBar;', '⥒'),
  HtmlEntityData('lEg;', '⪋'),
  HtmlEntityData('leg;', '⋚'),
  HtmlEntityData('leq;', '≤'),
  HtmlEntityData('leqq;', '≦'),
  HtmlEntityData('leqslant;', '⩽'),
  HtmlEntityData('les;', '⩽'),
  HtmlEntityData('lescc;', '⪨'),
  HtmlEntityData('lesdot;', '⩿'),
  HtmlEntityData('lesdoto;', '⪁'),
  HtmlEntityData('lesdotor;', '⪃'),
  HtmlEntityData('lesg;', '⋚︀'),
  HtmlEntityData('lesges;', '⪓'),
  HtmlEntityData('lessapprox;', '⪅'),
  HtmlEntityData('lessdot;', '⋖'),
  HtmlEntityData('lesseqgtr;', '⋚'),
  HtmlEntityData('lesseqqgtr;', '⪋'),
  HtmlEntityData('LessEqualGreater;', '⋚'),
  HtmlEntityData('LessFullEqual;', '≦'),
  HtmlEntityData('LessGreater;', '≶'),
  HtmlEntityData('lessgtr;', '≶'),
  HtmlEntityData('LessLess;', '⪡'),
  HtmlEntityData('lesssim;', '≲'),
  HtmlEntityData('LessSlantEqual;', '⩽'),
  HtmlEntityData('LessTilde;', '≲'),
  HtmlEntityData('lfisht;', '⥼'),
  HtmlEntityData('lfloor;', '⌊'),
  HtmlEntityData('Lfr;', '𝔏'),
  HtmlEntityData('lfr;', '𝔩'),
  HtmlEntityData('lg;', '≶'),
  HtmlEntityData('lgE;', '⪑'),
  HtmlEntityData('lHar;', '⥢'),
  HtmlEntityData('lhard;', '↽'),
  HtmlEntityData('lharu;', '↼'),
  HtmlEntityData('lharul;', '⥪'),
  HtmlEntityData('lhblk;', '▄'),
  HtmlEntityData('LJcy;', 'Љ'),
  HtmlEntityData('ljcy;', 'љ'),
  HtmlEntityData('Ll;', '⋘'),
  HtmlEntityData('ll;', '≪'),
  HtmlEntityData('llarr;', '⇇'),
  HtmlEntityData('llcorner;', '⌞'),
  HtmlEntityData('Lleftarrow;', '⇚'),
  HtmlEntityData('llhard;', '⥫'),
  HtmlEntityData('lltri;', '◺'),
  HtmlEntityData('Lmidot;', 'Ŀ'),
  HtmlEntityData('lmidot;', 'ŀ'),
  HtmlEntityData('lmoust;', '⎰'),
  HtmlEntityData('lmoustache;', '⎰'),
  HtmlEntityData('lnap;', '⪉'),
  HtmlEntityData('lnapprox;', '⪉'),
  HtmlEntityData('lnE;', '≨'),
  HtmlEntityData('lne;', '⪇'),
  HtmlEntityData('lneq;', '⪇'),
  HtmlEntityData('lneqq;', '≨'),
  HtmlEntityData('lnsim;', '⋦'),
  HtmlEntityData('loang;', '⟬'),
  HtmlEntityData('loarr;', '⇽'),
  HtmlEntityData('lobrk;', '⟦'),
  HtmlEntityData('LongLeftArrow;', '⟵'),
  HtmlEntityData('Longleftarrow;', '⟸'),
  HtmlEntityData('longleftarrow;', '⟵'),
  HtmlEntityData('LongLeftRightArrow;', '⟷'),
  HtmlEntityData('Longleftrightarrow;', '⟺'),
  HtmlEntityData('longleftrightarrow;', '⟷'),
  HtmlEntityData('longmapsto;', '⟼'),
  HtmlEntityData('LongRightArrow;', '⟶'),
  HtmlEntityData('Longrightarrow;', '⟹'),
  HtmlEntityData('longrightarrow;', '⟶'),
  HtmlEntityData('looparrowleft;', '↫'),
  HtmlEntityData('looparrowright;', '↬'),
  HtmlEntityData('lopar;', '⦅'),
  HtmlEntityData('Lopf;', '𝕃'),
  HtmlEntityData('lopf;', '𝕝'),
  HtmlEntityData('loplus;', '⨭'),
  HtmlEntityData('lotimes;', '⨴'),
  HtmlEntityData('lowast;', '∗'),
  HtmlEntityData('lowbar;', '_'),
  HtmlEntityData('LowerLeftArrow;', '↙'),
  HtmlEntityData('LowerRightArrow;', '↘'),
  HtmlEntityData('loz;', '◊'),
  HtmlEntityData('lozenge;', '◊'),
  HtmlEntityData('lozf;', '⧫'),
  HtmlEntityData('lpar;', '('),
  HtmlEntityData('lparlt;', '⦓'),
  HtmlEntityData('lrarr;', '⇆'),
  HtmlEntityData('lrcorner;', '⌟'),
  HtmlEntityData('lrhar;', '⇋'),
  HtmlEntityData('lrhard;', '⥭'),
  HtmlEntityData('lrm;', '‎'),
  HtmlEntityData('lrtri;', '⊿'),
  HtmlEntityData('lsaquo;', '‹'),
  HtmlEntityData('Lscr;', 'ℒ'),
  HtmlEntityData('lscr;', '𝓁'),
  HtmlEntityData('Lsh;', '↰'),
  HtmlEntityData('lsh;', '↰'),
  HtmlEntityData('lsim;', '≲'),
  HtmlEntityData('lsime;', '⪍'),
  HtmlEntityData('lsimg;', '⪏'),
  HtmlEntityData('lsqb;', '['),
  HtmlEntityData('lsquo;', '‘'),
  HtmlEntityData('lsquor;', '‚'),
  HtmlEntityData('Lstrok;', 'Ł'),
  HtmlEntityData('lstrok;', 'ł'),
  HtmlEntityData('LT;', '<'),
  HtmlEntityData('Lt;', '≪'),
  HtmlEntityData('lt;', '<'),
  HtmlEntityData('ltcc;', '⪦'),
  HtmlEntityData('ltcir;', '⩹'),
  HtmlEntityData('ltdot;', '⋖'),
  HtmlEntityData('lthree;', '⋋'),
  HtmlEntityData('ltimes;', '⋉'),
  HtmlEntityData('ltlarr;', '⥶'),
  HtmlEntityData('ltquest;', '⩻'),
  HtmlEntityData('ltri;', '◃'),
  HtmlEntityData('ltrie;', '⊴'),
  HtmlEntityData('ltrif;', '◂'),
  HtmlEntityData('ltrPar;', '⦖'),
  HtmlEntityData('lurdshar;', '⥊'),
  HtmlEntityData('luruhar;', '⥦'),
  HtmlEntityData('lvertneqq;', '≨︀'),
  HtmlEntityData('lvnE;', '≨︀'),
  HtmlEntityData('macr;', '¯'),
  HtmlEntityData('male;', '♂'),
  HtmlEntityData('malt;', '✠'),
  HtmlEntityData('maltese;', '✠'),
  HtmlEntityData('Map;', '⤅'),
  HtmlEntityData('map;', '↦'),
  HtmlEntityData('mapsto;', '↦'),
  HtmlEntityData('mapstodown;', '↧'),
  HtmlEntityData('mapstoleft;', '↤'),
  HtmlEntityData('mapstoup;', '↥'),
  HtmlEntityData('marker;', '▮'),
  HtmlEntityData('mcomma;', '⨩'),
  HtmlEntityData('Mcy;', 'М'),
  HtmlEntityData('mcy;', 'м'),
  HtmlEntityData('mdash;', '—'),
  HtmlEntityData('mDDot;', '∺'),
  HtmlEntityData('measuredangle;', '∡'),
  HtmlEntityData('MediumSpace;', ' '),
  HtmlEntityData('Mellintrf;', 'ℳ'),
  HtmlEntityData('Mfr;', '𝔐'),
  HtmlEntityData('mfr;', '𝔪'),
  HtmlEntityData('mho;', '℧'),
  HtmlEntityData('micro;', 'µ'),
  HtmlEntityData('mid;', '∣'),
  HtmlEntityData('midast;', '*'),
  HtmlEntityData('midcir;', '⫰'),
  HtmlEntityData('middot;', '·'),
  HtmlEntityData('minus;', '−'),
  HtmlEntityData('minusb;', '⊟'),
  HtmlEntityData('minusd;', '∸'),
  HtmlEntityData('minusdu;', '⨪'),
  HtmlEntityData('MinusPlus;', '∓'),
  HtmlEntityData('mlcp;', '⫛'),
  HtmlEntityData('mldr;', '…'),
  HtmlEntityData('mnplus;', '∓'),
  HtmlEntityData('models;', '⊧'),
  HtmlEntityData('Mopf;', '𝕄'),
  HtmlEntityData('mopf;', '𝕞'),
  HtmlEntityData('mp;', '∓'),
  HtmlEntityData('Mscr;', 'ℳ'),
  HtmlEntityData('mscr;', '𝓂'),
  HtmlEntityData('mstpos;', '∾'),
  HtmlEntityData('Mu;', 'Μ'),
  HtmlEntityData('mu;', 'μ'),
  HtmlEntityData('multimap;', '⊸'),
  HtmlEntityData('mumap;', '⊸'),
  HtmlEntityData('nabla;', '∇'),
  HtmlEntityData('Nacute;', 'Ń'),
  HtmlEntityData('nacute;', 'ń'),
  HtmlEntityData('nang;', '∠⃒'),
  HtmlEntityData('nap;', '≉'),
  HtmlEntityData('napE;', '⩰̸'),
  HtmlEntityData('napid;', '≋̸'),
  HtmlEntityData('napos;', 'ŉ'),
  HtmlEntityData('napprox;', '≉'),
  HtmlEntityData('natur;', '♮'),
  HtmlEntityData('natural;', '♮'),
  HtmlEntityData('naturals;', 'ℕ'),
  HtmlEntityData('nbsp;', ' '),
  HtmlEntityData('nbump;', '≎̸'),
  HtmlEntityData('nbumpe;', '≏̸'),
  HtmlEntityData('ncap;', '⩃'),
  HtmlEntityData('Ncaron;', 'Ň'),
  HtmlEntityData('ncaron;', 'ň'),
  HtmlEntityData('Ncedil;', 'Ņ'),
  HtmlEntityData('ncedil;', 'ņ'),
  HtmlEntityData('ncong;', '≇'),
  HtmlEntityData('ncongdot;', '⩭̸'),
  HtmlEntityData('ncup;', '⩂'),
  HtmlEntityData('Ncy;', 'Н'),
  HtmlEntityData('ncy;', 'н'),
  HtmlEntityData('ndash;', '–'),
  HtmlEntityData('ne;', '≠'),
  HtmlEntityData('nearhk;', '⤤'),
  HtmlEntityData('neArr;', '⇗'),
  HtmlEntityData('nearr;', '↗'),
  HtmlEntityData('nearrow;', '↗'),
  HtmlEntityData('nedot;', '≐̸'),
  HtmlEntityData('NegativeMediumSpace;', '​'),
  HtmlEntityData('NegativeThickSpace;', '​'),
  HtmlEntityData('NegativeThinSpace;', '​'),
  HtmlEntityData('NegativeVeryThinSpace;', '​'),
  HtmlEntityData('nequiv;', '≢'),
  HtmlEntityData('nesear;', '⤨'),
  HtmlEntityData('nesim;', '≂̸'),
  HtmlEntityData('NestedGreaterGreater;', '≫'),
  HtmlEntityData('NestedLessLess;', '≪'),
  HtmlEntityData('NewLine;', '\n'),
  HtmlEntityData('nexist;', '∄'),
  HtmlEntityData('nexists;', '∄'),
  HtmlEntityData('Nfr;', '𝔑'),
  HtmlEntityData('nfr;', '𝔫'),
  HtmlEntityData('ngE;', '≧̸'),
  HtmlEntityData('nge;', '≱'),
  HtmlEntityData('ngeq;', '≱'),
  HtmlEntityData('ngeqq;', '≧̸'),
  HtmlEntityData('ngeqslant;', '⩾̸'),
  HtmlEntityData('nges;', '⩾̸'),
  HtmlEntityData('nGg;', '⋙̸'),
  HtmlEntityData('ngsim;', '≵'),
  HtmlEntityData('nGt;', '≫⃒'),
  HtmlEntityData('ngt;', '≯'),
  HtmlEntityData('ngtr;', '≯'),
  HtmlEntityData('nGtv;', '≫̸'),
  HtmlEntityData('nhArr;', '⇎'),
  HtmlEntityData('nharr;', '↮'),
  HtmlEntityData('nhpar;', '⫲'),
  HtmlEntityData('ni;', '∋'),
  HtmlEntityData('nis;', '⋼'),
  HtmlEntityData('nisd;', '⋺'),
  HtmlEntityData('niv;', '∋'),
  HtmlEntityData('NJcy;', 'Њ'),
  HtmlEntityData('njcy;', 'њ'),
  HtmlEntityData('nlArr;', '⇍'),
  HtmlEntityData('nlarr;', '↚'),
  HtmlEntityData('nldr;', '‥'),
  HtmlEntityData('nlE;', '≦̸'),
  HtmlEntityData('nle;', '≰'),
  HtmlEntityData('nLeftarrow;', '⇍'),
  HtmlEntityData('nleftarrow;', '↚'),
  HtmlEntityData('nLeftrightarrow;', '⇎'),
  HtmlEntityData('nleftrightarrow;', '↮'),
  HtmlEntityData('nleq;', '≰'),
  HtmlEntityData('nleqq;', '≦̸'),
  HtmlEntityData('nleqslant;', '⩽̸'),
  HtmlEntityData('nles;', '⩽̸'),
  HtmlEntityData('nless;', '≮'),
  HtmlEntityData('nLl;', '⋘̸'),
  HtmlEntityData('nlsim;', '≴'),
  HtmlEntityData('nLt;', '≪⃒'),
  HtmlEntityData('nlt;', '≮'),
  HtmlEntityData('nltri;', '⋪'),
  HtmlEntityData('nltrie;', '⋬'),
  HtmlEntityData('nLtv;', '≪̸'),
  HtmlEntityData('nmid;', '∤'),
  HtmlEntityData('NoBreak;', '⁠'),
  HtmlEntityData('NonBreakingSpace;', ' '),
  HtmlEntityData('Nopf;', 'ℕ'),
  HtmlEntityData('nopf;', '𝕟'),
  HtmlEntityData('Not;', '⫬'),
  HtmlEntityData('not;', '¬'),
  HtmlEntityData('NotCongruent;', '≢'),
  HtmlEntityData('NotCupCap;', '≭'),
  HtmlEntityData('NotDoubleVerticalBar;', '∦'),
  HtmlEntityData('NotElement;', '∉'),
  HtmlEntityData('NotEqual;', '≠'),
  HtmlEntityData('NotEqualTilde;', '≂̸'),
  HtmlEntityData('NotExists;', '∄'),
  HtmlEntityData('NotGreater;', '≯'),
  HtmlEntityData('NotGreaterEqual;', '≱'),
  HtmlEntityData('NotGreaterFullEqual;', '≧̸'),
  HtmlEntityData('NotGreaterGreater;', '≫̸'),
  HtmlEntityData('NotGreaterLess;', '≹'),
  HtmlEntityData('NotGreaterSlantEqual;', '⩾̸'),
  HtmlEntityData('NotGreaterTilde;', '≵'),
  HtmlEntityData('NotHumpDownHump;', '≎̸'),
  HtmlEntityData('NotHumpEqual;', '≏̸'),
  HtmlEntityData('notin;', '∉'),
  HtmlEntityData('notindot;', '⋵̸'),
  HtmlEntityData('notinE;', '⋹̸'),
  HtmlEntityData('notinva;', '∉'),
  HtmlEntityData('notinvb;', '⋷'),
  HtmlEntityData('notinvc;', '⋶'),
  HtmlEntityData('NotLeftTriangle;', '⋪'),
  HtmlEntityData('NotLeftTriangleBar;', '⧏̸'),
  HtmlEntityData('NotLeftTriangleEqual;', '⋬'),
  HtmlEntityData('NotLess;', '≮'),
  HtmlEntityData('NotLessEqual;', '≰'),
  HtmlEntityData('NotLessGreater;', '≸'),
  HtmlEntityData('NotLessLess;', '≪̸'),
  HtmlEntityData('NotLessSlantEqual;', '⩽̸'),
  HtmlEntityData('NotLessTilde;', '≴'),
  HtmlEntityData('NotNestedGreaterGreater;', '⪢̸'),
  HtmlEntityData('NotNestedLessLess;', '⪡̸'),
  HtmlEntityData('notni;', '∌'),
  HtmlEntityData('notniva;', '∌'),
  HtmlEntityData('notnivb;', '⋾'),
  HtmlEntityData('notnivc;', '⋽'),
  HtmlEntityData('NotPrecedes;', '⊀'),
  HtmlEntityData('NotPrecedesEqual;', '⪯̸'),
  HtmlEntityData('NotPrecedesSlantEqual;', '⋠'),
  HtmlEntityData('NotReverseElement;', '∌'),
  HtmlEntityData('NotRightTriangle;', '⋫'),
  HtmlEntityData('NotRightTriangleBar;', '⧐̸'),
  HtmlEntityData('NotRightTriangleEqual;', '⋭'),
  HtmlEntityData('NotSquareSubset;', '⊏̸'),
  HtmlEntityData('NotSquareSubsetEqual;', '⋢'),
  HtmlEntityData('NotSquareSuperset;', '⊐̸'),
  HtmlEntityData('NotSquareSupersetEqual;', '⋣'),
  HtmlEntityData('NotSubset;', '⊂⃒'),
  HtmlEntityData('NotSubsetEqual;', '⊈'),
  HtmlEntityData('NotSucceeds;', '⊁'),
  HtmlEntityData('NotSucceedsEqual;', '⪰̸'),
  HtmlEntityData('NotSucceedsSlantEqual;', '⋡'),
  HtmlEntityData('NotSucceedsTilde;', '≿̸'),
  HtmlEntityData('NotSuperset;', '⊃⃒'),
  HtmlEntityData('NotSupersetEqual;', '⊉'),
  HtmlEntityData('NotTilde;', '≁'),
  HtmlEntityData('NotTildeEqual;', '≄'),
  HtmlEntityData('NotTildeFullEqual;', '≇'),
  HtmlEntityData('NotTildeTilde;', '≉'),
  HtmlEntityData('NotVerticalBar;', '∤'),
  HtmlEntityData('npar;', '∦'),
  HtmlEntityData('nparallel;', '∦'),
  HtmlEntityData('nparsl;', '⫽⃥'),
  HtmlEntityData('npart;', '∂̸'),
  HtmlEntityData('npolint;', '⨔'),
  HtmlEntityData('npr;', '⊀'),
  HtmlEntityData('nprcue;', '⋠'),
  HtmlEntityData('npre;', '⪯̸'),
  HtmlEntityData('nprec;', '⊀'),
  HtmlEntityData('npreceq;', '⪯̸'),
  HtmlEntityData('nrArr;', '⇏'),
  HtmlEntityData('nrarr;', '↛'),
  HtmlEntityData('nrarrc;', '⤳̸'),
  HtmlEntityData('nrarrw;', '↝̸'),
  HtmlEntityData('nRightarrow;', '⇏'),
  HtmlEntityData('nrightarrow;', '↛'),
  HtmlEntityData('nrtri;', '⋫'),
  HtmlEntityData('nrtrie;', '⋭'),
  HtmlEntityData('nsc;', '⊁'),
  HtmlEntityData('nsccue;', '⋡'),
  HtmlEntityData('nsce;', '⪰̸'),
  HtmlEntityData('Nscr;', '𝒩'),
  HtmlEntityData('nscr;', '𝓃'),
  HtmlEntityData('nshortmid;', '∤'),
  HtmlEntityData('nshortparallel;', '∦'),
  HtmlEntityData('nsim;', '≁'),
  HtmlEntityData('nsime;', '≄'),
  HtmlEntityData('nsimeq;', '≄'),
  HtmlEntityData('nsmid;', '∤'),
  HtmlEntityData('nspar;', '∦'),
  HtmlEntityData('nsqsube;', '⋢'),
  HtmlEntityData('nsqsupe;', '⋣'),
  HtmlEntityData('nsub;', '⊄'),
  HtmlEntityData('nsubE;', '⫅̸'),
  HtmlEntityData('nsube;', '⊈'),
  HtmlEntityData('nsubset;', '⊂⃒'),
  HtmlEntityData('nsubseteq;', '⊈'),
  HtmlEntityData('nsubseteqq;', '⫅̸'),
  HtmlEntityData('nsucc;', '⊁'),
  HtmlEntityData('nsucceq;', '⪰̸'),
  HtmlEntityData('nsup;', '⊅'),
  HtmlEntityData('nsupE;', '⫆̸'),
  HtmlEntityData('nsupe;', '⊉'),
  HtmlEntityData('nsupset;', '⊃⃒'),
  HtmlEntityData('nsupseteq;', '⊉'),
  HtmlEntityData('nsupseteqq;', '⫆̸'),
  HtmlEntityData('ntgl;', '≹'),
  HtmlEntityData('Ntilde;', 'Ñ'),
  HtmlEntityData('ntilde;', 'ñ'),
  HtmlEntityData('ntlg;', '≸'),
  HtmlEntityData('ntriangleleft;', '⋪'),
  HtmlEntityData('ntrianglelefteq;', '⋬'),
  HtmlEntityData('ntriangleright;', '⋫'),
  HtmlEntityData('ntrianglerighteq;', '⋭'),
  HtmlEntityData('Nu;', 'Ν'),
  HtmlEntityData('nu;', 'ν'),
  HtmlEntityData('num;', '#'),
  HtmlEntityData('numero;', '№'),
  HtmlEntityData('numsp;', ' '),
  HtmlEntityData('nvap;', '≍⃒'),
  HtmlEntityData('nVDash;', '⊯'),
  HtmlEntityData('nVdash;', '⊮'),
  HtmlEntityData('nvDash;', '⊭'),
  HtmlEntityData('nvdash;', '⊬'),
  HtmlEntityData('nvge;', '≥⃒'),
  HtmlEntityData('nvgt;', '>⃒'),
  HtmlEntityData('nvHarr;', '⤄'),
  HtmlEntityData('nvinfin;', '⧞'),
  HtmlEntityData('nvlArr;', '⤂'),
  HtmlEntityData('nvle;', '≤⃒'),
  HtmlEntityData('nvlt;', '<⃒'),
  HtmlEntityData('nvltrie;', '⊴⃒'),
  HtmlEntityData('nvrArr;', '⤃'),
  HtmlEntityData('nvrtrie;', '⊵⃒'),
  HtmlEntityData('nvsim;', '∼⃒'),
  HtmlEntityData('nwarhk;', '⤣'),
  HtmlEntityData('nwArr;', '⇖'),
  HtmlEntityData('nwarr;', '↖'),
  HtmlEntityData('nwarrow;', '↖'),
  HtmlEntityData('nwnear;', '⤧'),
  HtmlEntityData('Oacute;', 'Ó'),
  HtmlEntityData('oacute;', 'ó'),
  HtmlEntityData('oast;', '⊛'),
  HtmlEntityData('ocir;', '⊚'),
  HtmlEntityData('Ocirc;', 'Ô'),
  HtmlEntityData('ocirc;', 'ô'),
  HtmlEntityData('Ocy;', 'О'),
  HtmlEntityData('ocy;', 'о'),
  HtmlEntityData('odash;', '⊝'),
  HtmlEntityData('Odblac;', 'Ő'),
  HtmlEntityData('odblac;', 'ő'),
  HtmlEntityData('odiv;', '⨸'),
  HtmlEntityData('odot;', '⊙'),
  HtmlEntityData('odsold;', '⦼'),
  HtmlEntityData('OElig;', 'Œ'),
  HtmlEntityData('oelig;', 'œ'),
  HtmlEntityData('ofcir;', '⦿'),
  HtmlEntityData('Ofr;', '𝔒'),
  HtmlEntityData('ofr;', '𝔬'),
  HtmlEntityData('ogon;', '˛'),
  HtmlEntityData('Ograve;', 'Ò'),
  HtmlEntityData('ograve;', 'ò'),
  HtmlEntityData('ogt;', '⧁'),
  HtmlEntityData('ohbar;', '⦵'),
  HtmlEntityData('ohm;', 'Ω'),
  HtmlEntityData('oint;', '∮'),
  HtmlEntityData('olarr;', '↺'),
  HtmlEntityData('olcir;', '⦾'),
  HtmlEntityData('olcross;', '⦻'),
  HtmlEntityData('oline;', '‾'),
  HtmlEntityData('olt;', '⧀'),
  HtmlEntityData('Omacr;', 'Ō'),
  HtmlEntityData('omacr;', 'ō'),
  HtmlEntityData('Omega;', 'Ω'),
  HtmlEntityData('omega;', 'ω'),
  HtmlEntityData('Omicron;', 'Ο'),
  HtmlEntityData('omicron;', 'ο'),
  HtmlEntityData('omid;', '⦶'),
  HtmlEntityData('ominus;', '⊖'),
  HtmlEntityData('Oopf;', '𝕆'),
  HtmlEntityData('oopf;', '𝕠'),
  HtmlEntityData('opar;', '⦷'),
  HtmlEntityData('OpenCurlyDoubleQuote;', '“'),
  HtmlEntityData('OpenCurlyQuote;', '‘'),
  HtmlEntityData('operp;', '⦹'),
  HtmlEntityData('oplus;', '⊕'),
  HtmlEntityData('Or;', '⩔'),
  HtmlEntityData('or;', '∨'),
  HtmlEntityData('orarr;', '↻'),
  HtmlEntityData('ord;', '⩝'),
  HtmlEntityData('order;', 'ℴ'),
  HtmlEntityData('orderof;', 'ℴ'),
  HtmlEntityData('ordf;', 'ª'),
  HtmlEntityData('ordm;', 'º'),
  HtmlEntityData('origof;', '⊶'),
  HtmlEntityData('oror;', '⩖'),
  HtmlEntityData('orslope;', '⩗'),
  HtmlEntityData('orv;', '⩛'),
  HtmlEntityData('oS;', 'Ⓢ'),
  HtmlEntityData('Oscr;', '𝒪'),
  HtmlEntityData('oscr;', 'ℴ'),
  HtmlEntityData('Oslash;', 'Ø'),
  HtmlEntityData('oslash;', 'ø'),
  HtmlEntityData('osol;', '⊘'),
  HtmlEntityData('Otilde;', 'Õ'),
  HtmlEntityData('otilde;', 'õ'),
  HtmlEntityData('Otimes;', '⨷'),
  HtmlEntityData('otimes;', '⊗'),
  HtmlEntityData('otimesas;', '⨶'),
  HtmlEntityData('Ouml;', 'Ö'),
  HtmlEntityData('ouml;', 'ö'),
  HtmlEntityData('ovbar;', '⌽'),
  HtmlEntityData('OverBar;', '‾'),
  HtmlEntityData('OverBrace;', '⏞'),
  HtmlEntityData('OverBracket;', '⎴'),
  HtmlEntityData('OverParenthesis;', '⏜'),
  HtmlEntityData('par;', '∥'),
  HtmlEntityData('para;', '¶'),
  HtmlEntityData('parallel;', '∥'),
  HtmlEntityData('parsim;', '⫳'),
  HtmlEntityData('parsl;', '⫽'),
  HtmlEntityData('part;', '∂'),
  HtmlEntityData('PartialD;', '∂'),
  HtmlEntityData('Pcy;', 'П'),
  HtmlEntityData('pcy;', 'п'),
  HtmlEntityData('percnt;', '%'),
  HtmlEntityData('period;', '.'),
  HtmlEntityData('permil;', '‰'),
  HtmlEntityData('perp;', '⊥'),
  HtmlEntityData('pertenk;', '‱'),
  HtmlEntityData('Pfr;', '𝔓'),
  HtmlEntityData('pfr;', '𝔭'),
  HtmlEntityData('Phi;', 'Φ'),
  HtmlEntityData('phi;', 'φ'),
  HtmlEntityData('phiv;', 'ϕ'),
  HtmlEntityData('phmmat;', 'ℳ'),
  HtmlEntityData('phone;', '☎'),
  HtmlEntityData('Pi;', 'Π'),
  HtmlEntityData('pi;', 'π'),
  HtmlEntityData('pitchfork;', '⋔'),
  HtmlEntityData('piv;', 'ϖ'),
  HtmlEntityData('planck;', 'ℏ'),
  HtmlEntityData('planckh;', 'ℎ'),
  HtmlEntityData('plankv;', 'ℏ'),
  HtmlEntityData('plus;', '+'),
  HtmlEntityData('plusacir;', '⨣'),
  HtmlEntityData('plusb;', '⊞'),
  HtmlEntityData('pluscir;', '⨢'),
  HtmlEntityData('plusdo;', '∔'),
  HtmlEntityData('plusdu;', '⨥'),
  HtmlEntityData('pluse;', '⩲'),
  HtmlEntityData('PlusMinus;', '±'),
  HtmlEntityData('plusmn;', '±'),
  HtmlEntityData('plussim;', '⨦'),
  HtmlEntityData('plustwo;', '⨧'),
  HtmlEntityData('pm;', '±'),
  HtmlEntityData('Poincareplane;', 'ℌ'),
  HtmlEntityData('pointint;', '⨕'),
  HtmlEntityData('Popf;', 'ℙ'),
  HtmlEntityData('popf;', '𝕡'),
  HtmlEntityData('pound;', '£'),
  HtmlEntityData('Pr;', '⪻'),
  HtmlEntityData('pr;', '≺'),
  HtmlEntityData('prap;', '⪷'),
  HtmlEntityData('prcue;', '≼'),
  HtmlEntityData('prE;', '⪳'),
  HtmlEntityData('pre;', '⪯'),
  HtmlEntityData('prec;', '≺'),
  HtmlEntityData('precapprox;', '⪷'),
  HtmlEntityData('preccurlyeq;', '≼'),
  HtmlEntityData('Precedes;', '≺'),
  HtmlEntityData('PrecedesEqual;', '⪯'),
  HtmlEntityData('PrecedesSlantEqual;', '≼'),
  HtmlEntityData('PrecedesTilde;', '≾'),
  HtmlEntityData('preceq;', '⪯'),
  HtmlEntityData('precnapprox;', '⪹'),
  HtmlEntityData('precneqq;', '⪵'),
  HtmlEntityData('precnsim;', '⋨'),
  HtmlEntityData('precsim;', '≾'),
  HtmlEntityData('Prime;', '″'),
  HtmlEntityData('prime;', '′'),
  HtmlEntityData('primes;', 'ℙ'),
  HtmlEntityData('prnap;', '⪹'),
  HtmlEntityData('prnE;', '⪵'),
  HtmlEntityData('prnsim;', '⋨'),
  HtmlEntityData('prod;', '∏'),
  HtmlEntityData('Product;', '∏'),
  HtmlEntityData('profalar;', '⌮'),
  HtmlEntityData('profline;', '⌒'),
  HtmlEntityData('profsurf;', '⌓'),
  HtmlEntityData('prop;', '∝'),
  HtmlEntityData('Proportion;', '∷'),
  HtmlEntityData('Proportional;', '∝'),
  HtmlEntityData('propto;', '∝'),
  HtmlEntityData('prsim;', '≾'),
  HtmlEntityData('prurel;', '⊰'),
  HtmlEntityData('Pscr;', '𝒫'),
  HtmlEntityData('pscr;', '𝓅'),
  HtmlEntityData('Psi;', 'Ψ'),
  HtmlEntityData('psi;', 'ψ'),
  HtmlEntityData('puncsp;', ' '),
  HtmlEntityData('Qfr;', '𝔔'),
  HtmlEntityData('qfr;', '𝔮'),
  HtmlEntityData('qint;', '⨌'),
  HtmlEntityData('Qopf;', 'ℚ'),
  HtmlEntityData('qopf;', '𝕢'),
  HtmlEntityData('qprime;', '⁗'),
  HtmlEntityData('Qscr;', '𝒬'),
  HtmlEntityData('qscr;', '𝓆'),
  HtmlEntityData('quaternions;', 'ℍ'),
  HtmlEntityData('quatint;', '⨖'),
  HtmlEntityData('quest;', '?'),
  HtmlEntityData('questeq;', '≟'),
  HtmlEntityData('QUOT;', '"'),
  HtmlEntityData('quot;', '"'),
  HtmlEntityData('rAarr;', '⇛'),
  HtmlEntityData('race;', '∽̱'),
  HtmlEntityData('Racute;', 'Ŕ'),
  HtmlEntityData('racute;', 'ŕ'),
  HtmlEntityData('radic;', '√'),
  HtmlEntityData('raemptyv;', '⦳'),
  HtmlEntityData('Rang;', '⟫'),
  HtmlEntityData('rang;', '⟩'),
  HtmlEntityData('rangd;', '⦒'),
  HtmlEntityData('range;', '⦥'),
  HtmlEntityData('rangle;', '⟩'),
  HtmlEntityData('raquo;', '»'),
  HtmlEntityData('Rarr;', '↠'),
  HtmlEntityData('rArr;', '⇒'),
  HtmlEntityData('rarr;', '→'),
  HtmlEntityData('rarrap;', '⥵'),
  HtmlEntityData('rarrb;', '⇥'),
  HtmlEntityData('rarrbfs;', '⤠'),
  HtmlEntityData('rarrc;', '⤳'),
  HtmlEntityData('rarrfs;', '⤞'),
  HtmlEntityData('rarrhk;', '↪'),
  HtmlEntityData('rarrlp;', '↬'),
  HtmlEntityData('rarrpl;', '⥅'),
  HtmlEntityData('rarrsim;', '⥴'),
  HtmlEntityData('Rarrtl;', '⤖'),
  HtmlEntityData('rarrtl;', '↣'),
  HtmlEntityData('rarrw;', '↝'),
  HtmlEntityData('rAtail;', '⤜'),
  HtmlEntityData('ratail;', '⤚'),
  HtmlEntityData('ratio;', '∶'),
  HtmlEntityData('rationals;', 'ℚ'),
  HtmlEntityData('RBarr;', '⤐'),
  HtmlEntityData('rBarr;', '⤏'),
  HtmlEntityData('rbarr;', '⤍'),
  HtmlEntityData('rbbrk;', '❳'),
  HtmlEntityData('rbrace;', '}'),
  HtmlEntityData('rbrack;', ']'),
  HtmlEntityData('rbrke;', '⦌'),
  HtmlEntityData('rbrksld;', '⦎'),
  HtmlEntityData('rbrkslu;', '⦐'),
  HtmlEntityData('Rcaron;', 'Ř'),
  HtmlEntityData('rcaron;', 'ř'),
  HtmlEntityData('Rcedil;', 'Ŗ'),
  HtmlEntityData('rcedil;', 'ŗ'),
  HtmlEntityData('rceil;', '⌉'),
  HtmlEntityData('rcub;', '}'),
  HtmlEntityData('Rcy;', 'Р'),
  HtmlEntityData('rcy;', 'р'),
  HtmlEntityData('rdca;', '⤷'),
  HtmlEntityData('rdldhar;', '⥩'),
  HtmlEntityData('rdquo;', '”'),
  HtmlEntityData('rdquor;', '”'),
  HtmlEntityData('rdsh;', '↳'),
  HtmlEntityData('Re;', 'ℜ'),
  HtmlEntityData('real;', 'ℜ'),
  HtmlEntityData('realine;', 'ℛ'),
  HtmlEntityData('realpart;', 'ℜ'),
  HtmlEntityData('reals;', 'ℝ'),
  HtmlEntityData('rect;', '▭'),
  HtmlEntityData('REG;', '®'),
  HtmlEntityData('reg;', '®'),
  HtmlEntityData('ReverseElement;', '∋'),
  HtmlEntityData('ReverseEquilibrium;', '⇋'),
  HtmlEntityData('ReverseUpEquilibrium;', '⥯'),
  HtmlEntityData('rfisht;', '⥽'),
  HtmlEntityData('rfloor;', '⌋'),
  HtmlEntityData('Rfr;', 'ℜ'),
  HtmlEntityData('rfr;', '𝔯'),
  HtmlEntityData('rHar;', '⥤'),
  HtmlEntityData('rhard;', '⇁'),
  HtmlEntityData('rharu;', '⇀'),
  HtmlEntityData('rharul;', '⥬'),
  HtmlEntityData('Rho;', 'Ρ'),
  HtmlEntityData('rho;', 'ρ'),
  HtmlEntityData('rhov;', 'ϱ'),
  HtmlEntityData('RightAngleBracket;', '⟩'),
  HtmlEntityData('RightArrow;', '→'),
  HtmlEntityData('Rightarrow;', '⇒'),
  HtmlEntityData('rightarrow;', '→'),
  HtmlEntityData('RightArrowBar;', '⇥'),
  HtmlEntityData('RightArrowLeftArrow;', '⇄'),
  HtmlEntityData('rightarrowtail;', '↣'),
  HtmlEntityData('RightCeiling;', '⌉'),
  HtmlEntityData('RightDoubleBracket;', '⟧'),
  HtmlEntityData('RightDownTeeVector;', '⥝'),
  HtmlEntityData('RightDownVector;', '⇂'),
  HtmlEntityData('RightDownVectorBar;', '⥕'),
  HtmlEntityData('RightFloor;', '⌋'),
  HtmlEntityData('rightharpoondown;', '⇁'),
  HtmlEntityData('rightharpoonup;', '⇀'),
  HtmlEntityData('rightleftarrows;', '⇄'),
  HtmlEntityData('rightleftharpoons;', '⇌'),
  HtmlEntityData('rightrightarrows;', '⇉'),
  HtmlEntityData('rightsquigarrow;', '↝'),
  HtmlEntityData('RightTee;', '⊢'),
  HtmlEntityData('RightTeeArrow;', '↦'),
  HtmlEntityData('RightTeeVector;', '⥛'),
  HtmlEntityData('rightthreetimes;', '⋌'),
  HtmlEntityData('RightTriangle;', '⊳'),
  HtmlEntityData('RightTriangleBar;', '⧐'),
  HtmlEntityData('RightTriangleEqual;', '⊵'),
  HtmlEntityData('RightUpDownVector;', '⥏'),
  HtmlEntityData('RightUpTeeVector;', '⥜'),
  HtmlEntityData('RightUpVector;', '↾'),
  HtmlEntityData('RightUpVectorBar;', '⥔'),
  HtmlEntityData('RightVector;', '⇀'),
  HtmlEntityData('RightVectorBar;', '⥓'),
  HtmlEntityData('ring;', '˚'),
  HtmlEntityData('risingdotseq;', '≓'),
  HtmlEntityData('rlarr;', '⇄'),
  HtmlEntityData('rlhar;', '⇌'),
  HtmlEntityData('rlm;', '‏'),
  HtmlEntityData('rmoust;', '⎱'),
  HtmlEntityData('rmoustache;', '⎱'),
  HtmlEntityData('rnmid;', '⫮'),
  HtmlEntityData('roang;', '⟭'),
  HtmlEntityData('roarr;', '⇾'),
  HtmlEntityData('robrk;', '⟧'),
  HtmlEntityData('ropar;', '⦆'),
  HtmlEntityData('Ropf;', 'ℝ'),
  HtmlEntityData('ropf;', '𝕣'),
  HtmlEntityData('roplus;', '⨮'),
  HtmlEntityData('rotimes;', '⨵'),
  HtmlEntityData('RoundImplies;', '⥰'),
  HtmlEntityData('rpar;', ')'),
  HtmlEntityData('rpargt;', '⦔'),
  HtmlEntityData('rppolint;', '⨒'),
  HtmlEntityData('rrarr;', '⇉'),
  HtmlEntityData('Rrightarrow;', '⇛'),
  HtmlEntityData('rsaquo;', '›'),
  HtmlEntityData('Rscr;', 'ℛ'),
  HtmlEntityData('rscr;', '𝓇'),
  HtmlEntityData('Rsh;', '↱'),
  HtmlEntityData('rsh;', '↱'),
  HtmlEntityData('rsqb;', ']'),
  HtmlEntityData('rsquo;', '’'),
  HtmlEntityData('rsquor;', '’'),
  HtmlEntityData('rthree;', '⋌'),
  HtmlEntityData('rtimes;', '⋊'),
  HtmlEntityData('rtri;', '▹'),
  HtmlEntityData('rtrie;', '⊵'),
  HtmlEntityData('rtrif;', '▸'),
  HtmlEntityData('rtriltri;', '⧎'),
  HtmlEntityData('RuleDelayed;', '⧴'),
  HtmlEntityData('ruluhar;', '⥨'),
  HtmlEntityData('rx;', '℞'),
  HtmlEntityData('Sacute;', 'Ś'),
  HtmlEntityData('sacute;', 'ś'),
  HtmlEntityData('sbquo;', '‚'),
  HtmlEntityData('Sc;', '⪼'),
  HtmlEntityData('sc;', '≻'),
  HtmlEntityData('scap;', '⪸'),
  HtmlEntityData('Scaron;', 'Š'),
  HtmlEntityData('scaron;', 'š'),
  HtmlEntityData('sccue;', '≽'),
  HtmlEntityData('scE;', '⪴'),
  HtmlEntityData('sce;', '⪰'),
  HtmlEntityData('Scedil;', 'Ş'),
  HtmlEntityData('scedil;', 'ş'),
  HtmlEntityData('Scirc;', 'Ŝ'),
  HtmlEntityData('scirc;', 'ŝ'),
  HtmlEntityData('scnap;', '⪺'),
  HtmlEntityData('scnE;', '⪶'),
  HtmlEntityData('scnsim;', '⋩'),
  HtmlEntityData('scpolint;', '⨓'),
  HtmlEntityData('scsim;', '≿'),
  HtmlEntityData('Scy;', 'С'),
  HtmlEntityData('scy;', 'с'),
  HtmlEntityData('sdot;', '⋅'),
  HtmlEntityData('sdotb;', '⊡'),
  HtmlEntityData('sdote;', '⩦'),
  HtmlEntityData('searhk;', '⤥'),
  HtmlEntityData('seArr;', '⇘'),
  HtmlEntityData('searr;', '↘'),
  HtmlEntityData('searrow;', '↘'),
  HtmlEntityData('sect;', '§'),
  HtmlEntityData('semi;', ';'),
  HtmlEntityData('seswar;', '⤩'),
  HtmlEntityData('setminus;', '∖'),
  HtmlEntityData('setmn;', '∖'),
  HtmlEntityData('sext;', '✶'),
  HtmlEntityData('Sfr;', '𝔖'),
  HtmlEntityData('sfr;', '𝔰'),
  HtmlEntityData('sfrown;', '⌢'),
  HtmlEntityData('sharp;', '♯'),
  HtmlEntityData('SHCHcy;', 'Щ'),
  HtmlEntityData('shchcy;', 'щ'),
  HtmlEntityData('SHcy;', 'Ш'),
  HtmlEntityData('shcy;', 'ш'),
  HtmlEntityData('ShortDownArrow;', '↓'),
  HtmlEntityData('ShortLeftArrow;', '←'),
  HtmlEntityData('shortmid;', '∣'),
  HtmlEntityData('shortparallel;', '∥'),
  HtmlEntityData('ShortRightArrow;', '→'),
  HtmlEntityData('ShortUpArrow;', '↑'),
  HtmlEntityData('shy;', '­'),
  HtmlEntityData('Sigma;', 'Σ'),
  HtmlEntityData('sigma;', 'σ'),
  HtmlEntityData('sigmaf;', 'ς'),
  HtmlEntityData('sigmav;', 'ς'),
  HtmlEntityData('sim;', '∼'),
  HtmlEntityData('simdot;', '⩪'),
  HtmlEntityData('sime;', '≃'),
  HtmlEntityData('simeq;', '≃'),
  HtmlEntityData('simg;', '⪞'),
  HtmlEntityData('simgE;', '⪠'),
  HtmlEntityData('siml;', '⪝'),
  HtmlEntityData('simlE;', '⪟'),
  HtmlEntityData('simne;', '≆'),
  HtmlEntityData('simplus;', '⨤'),
  HtmlEntityData('simrarr;', '⥲'),
  HtmlEntityData('slarr;', '←'),
  HtmlEntityData('SmallCircle;', '∘'),
  HtmlEntityData('smallsetminus;', '∖'),
  HtmlEntityData('smashp;', '⨳'),
  HtmlEntityData('smeparsl;', '⧤'),
  HtmlEntityData('smid;', '∣'),
  HtmlEntityData('smile;', '⌣'),
  HtmlEntityData('smt;', '⪪'),
  HtmlEntityData('smte;', '⪬'),
  HtmlEntityData('smtes;', '⪬︀'),
  HtmlEntityData('SOFTcy;', 'Ь'),
  HtmlEntityData('softcy;', 'ь'),
  HtmlEntityData('sol;', '/'),
  HtmlEntityData('solb;', '⧄'),
  HtmlEntityData('solbar;', '⌿'),
  HtmlEntityData('Sopf;', '𝕊'),
  HtmlEntityData('sopf;', '𝕤'),
  HtmlEntityData('spades;', '♠'),
  HtmlEntityData('spadesuit;', '♠'),
  HtmlEntityData('spar;', '∥'),
  HtmlEntityData('sqcap;', '⊓'),
  HtmlEntityData('sqcaps;', '⊓︀'),
  HtmlEntityData('sqcup;', '⊔'),
  HtmlEntityData('sqcups;', '⊔︀'),
  HtmlEntityData('Sqrt;', '√'),
  HtmlEntityData('sqsub;', '⊏'),
  HtmlEntityData('sqsube;', '⊑'),
  HtmlEntityData('sqsubset;', '⊏'),
  HtmlEntityData('sqsubseteq;', '⊑'),
  HtmlEntityData('sqsup;', '⊐'),
  HtmlEntityData('sqsupe;', '⊒'),
  HtmlEntityData('sqsupset;', '⊐'),
  HtmlEntityData('sqsupseteq;', '⊒'),
  HtmlEntityData('squ;', '□'),
  HtmlEntityData('Square;', '□'),
  HtmlEntityData('square;', '□'),
  HtmlEntityData('SquareIntersection;', '⊓'),
  HtmlEntityData('SquareSubset;', '⊏'),
  HtmlEntityData('SquareSubsetEqual;', '⊑'),
  HtmlEntityData('SquareSuperset;', '⊐'),
  HtmlEntityData('SquareSupersetEqual;', '⊒'),
  HtmlEntityData('SquareUnion;', '⊔'),
  HtmlEntityData('squarf;', '▪'),
  HtmlEntityData('squf;', '▪'),
  HtmlEntityData('srarr;', '→'),
  HtmlEntityData('Sscr;', '𝒮'),
  HtmlEntityData('sscr;', '𝓈'),
  HtmlEntityData('ssetmn;', '∖'),
  HtmlEntityData('ssmile;', '⌣'),
  HtmlEntityData('sstarf;', '⋆'),
  HtmlEntityData('Star;', '⋆'),
  HtmlEntityData('star;', '☆'),
  HtmlEntityData('starf;', '★'),
  HtmlEntityData('straightepsilon;', 'ϵ'),
  HtmlEntityData('straightphi;', 'ϕ'),
  HtmlEntityData('strns;', '¯'),
  HtmlEntityData('Sub;', '⋐'),
  HtmlEntityData('sub;', '⊂'),
  HtmlEntityData('subdot;', '⪽'),
  HtmlEntityData('subE;', '⫅'),
  HtmlEntityData('sube;', '⊆'),
  HtmlEntityData('subedot;', '⫃'),
  HtmlEntityData('submult;', '⫁'),
  HtmlEntityData('subnE;', '⫋'),
  HtmlEntityData('subne;', '⊊'),
  HtmlEntityData('subplus;', '⪿'),
  HtmlEntityData('subrarr;', '⥹'),
  HtmlEntityData('Subset;', '⋐'),
  HtmlEntityData('subset;', '⊂'),
  HtmlEntityData('subseteq;', '⊆'),
  HtmlEntityData('subseteqq;', '⫅'),
  HtmlEntityData('SubsetEqual;', '⊆'),
  HtmlEntityData('subsetneq;', '⊊'),
  HtmlEntityData('subsetneqq;', '⫋'),
  HtmlEntityData('subsim;', '⫇'),
  HtmlEntityData('subsub;', '⫕'),
  HtmlEntityData('subsup;', '⫓'),
  HtmlEntityData('succ;', '≻'),
  HtmlEntityData('succapprox;', '⪸'),
  HtmlEntityData('succcurlyeq;', '≽'),
  HtmlEntityData('Succeeds;', '≻'),
  HtmlEntityData('SucceedsEqual;', '⪰'),
  HtmlEntityData('SucceedsSlantEqual;', '≽'),
  HtmlEntityData('SucceedsTilde;', '≿'),
  HtmlEntityData('succeq;', '⪰'),
  HtmlEntityData('succnapprox;', '⪺'),
  HtmlEntityData('succneqq;', '⪶'),
  HtmlEntityData('succnsim;', '⋩'),
  HtmlEntityData('succsim;', '≿'),
  HtmlEntityData('SuchThat;', '∋'),
  HtmlEntityData('Sum;', '∑'),
  HtmlEntityData('sum;', '∑'),
  HtmlEntityData('sung;', '♪'),
  HtmlEntityData('Sup;', '⋑'),
  HtmlEntityData('sup;', '⊃'),
  HtmlEntityData('sup1;', '¹'),
  HtmlEntityData('sup2;', '²'),
  HtmlEntityData('sup3;', '³'),
  HtmlEntityData('supdot;', '⪾'),
  HtmlEntityData('supdsub;', '⫘'),
  HtmlEntityData('supE;', '⫆'),
  HtmlEntityData('supe;', '⊇'),
  HtmlEntityData('supedot;', '⫄'),
  HtmlEntityData('Superset;', '⊃'),
  HtmlEntityData('SupersetEqual;', '⊇'),
  HtmlEntityData('suphsol;', '⟉'),
  HtmlEntityData('suphsub;', '⫗'),
  HtmlEntityData('suplarr;', '⥻'),
  HtmlEntityData('supmult;', '⫂'),
  HtmlEntityData('supnE;', '⫌'),
  HtmlEntityData('supne;', '⊋'),
  HtmlEntityData('supplus;', '⫀'),
  HtmlEntityData('Supset;', '⋑'),
  HtmlEntityData('supset;', '⊃'),
  HtmlEntityData('supseteq;', '⊇'),
  HtmlEntityData('supseteqq;', '⫆'),
  HtmlEntityData('supsetneq;', '⊋'),
  HtmlEntityData('supsetneqq;', '⫌'),
  HtmlEntityData('supsim;', '⫈'),
  HtmlEntityData('supsub;', '⫔'),
  HtmlEntityData('supsup;', '⫖'),
  HtmlEntityData('swarhk;', '⤦'),
  HtmlEntityData('swArr;', '⇙'),
  HtmlEntityData('swarr;', '↙'),
  HtmlEntityData('swarrow;', '↙'),
  HtmlEntityData('swnwar;', '⤪'),
  HtmlEntityData('szlig;', 'ß'),
  HtmlEntityData('Tab;', '\t'),
  HtmlEntityData('target;', '⌖'),
  HtmlEntityData('Tau;', 'Τ'),
  HtmlEntityData('tau;', 'τ'),
  HtmlEntityData('tbrk;', '⎴'),
  HtmlEntityData('Tcaron;', 'Ť'),
  HtmlEntityData('tcaron;', 'ť'),
  HtmlEntityData('Tcedil;', 'Ţ'),
  HtmlEntityData('tcedil;', 'ţ'),
  HtmlEntityData('Tcy;', 'Т'),
  HtmlEntityData('tcy;', 'т'),
  HtmlEntityData('tdot;', '⃛'),
  HtmlEntityData('telrec;', '⌕'),
  HtmlEntityData('Tfr;', '𝔗'),
  HtmlEntityData('tfr;', '𝔱'),
  HtmlEntityData('there4;', '∴'),
  HtmlEntityData('Therefore;', '∴'),
  HtmlEntityData('therefore;', '∴'),
  HtmlEntityData('Theta;', 'Θ'),
  HtmlEntityData('theta;', 'θ'),
  HtmlEntityData('thetasym;', 'ϑ'),
  HtmlEntityData('thetav;', 'ϑ'),
  HtmlEntityData('thickapprox;', '≈'),
  HtmlEntityData('thicksim;', '∼'),
  HtmlEntityData('ThickSpace;', '  '),
  HtmlEntityData('thinsp;', ' '),
  HtmlEntityData('ThinSpace;', ' '),
  HtmlEntityData('thkap;', '≈'),
  HtmlEntityData('thksim;', '∼'),
  HtmlEntityData('THORN;', 'Þ'),
  HtmlEntityData('thorn;', 'þ'),
  HtmlEntityData('Tilde;', '∼'),
  HtmlEntityData('tilde;', '˜'),
  HtmlEntityData('TildeEqual;', '≃'),
  HtmlEntityData('TildeFullEqual;', '≅'),
  HtmlEntityData('TildeTilde;', '≈'),
  HtmlEntityData('times;', '×'),
  HtmlEntityData('timesb;', '⊠'),
  HtmlEntityData('timesbar;', '⨱'),
  HtmlEntityData('timesd;', '⨰'),
  HtmlEntityData('tint;', '∭'),
  HtmlEntityData('toea;', '⤨'),
  HtmlEntityData('top;', '⊤'),
  HtmlEntityData('topbot;', '⌶'),
  HtmlEntityData('topcir;', '⫱'),
  HtmlEntityData('Topf;', '𝕋'),
  HtmlEntityData('topf;', '𝕥'),
  HtmlEntityData('topfork;', '⫚'),
  HtmlEntityData('tosa;', '⤩'),
  HtmlEntityData('tprime;', '‴'),
  HtmlEntityData('TRADE;', '™'),
  HtmlEntityData('trade;', '™'),
  HtmlEntityData('triangle;', '▵'),
  HtmlEntityData('triangledown;', '▿'),
  HtmlEntityData('triangleleft;', '◃'),
  HtmlEntityData('trianglelefteq;', '⊴'),
  HtmlEntityData('triangleq;', '≜'),
  HtmlEntityData('triangleright;', '▹'),
  HtmlEntityData('trianglerighteq;', '⊵'),
  HtmlEntityData('tridot;', '◬'),
  HtmlEntityData('trie;', '≜'),
  HtmlEntityData('triminus;', '⨺'),
  HtmlEntityData('TripleDot;', '⃛'),
  HtmlEntityData('triplus;', '⨹'),
  HtmlEntityData('trisb;', '⧍'),
  HtmlEntityData('tritime;', '⨻'),
  HtmlEntityData('trpezium;', '⏢'),
  HtmlEntityData('Tscr;', '𝒯'),
  HtmlEntityData('tscr;', '𝓉'),
  HtmlEntityData('TScy;', 'Ц'),
  HtmlEntityData('tscy;', 'ц'),
  HtmlEntityData('TSHcy;', 'Ћ'),
  HtmlEntityData('tshcy;', 'ћ'),
  HtmlEntityData('Tstrok;', 'Ŧ'),
  HtmlEntityData('tstrok;', 'ŧ'),
  HtmlEntityData('twixt;', '≬'),
  HtmlEntityData('twoheadleftarrow;', '↞'),
  HtmlEntityData('twoheadrightarrow;', '↠'),
  HtmlEntityData('Uacute;', 'Ú'),
  HtmlEntityData('uacute;', 'ú'),
  HtmlEntityData('Uarr;', '↟'),
  HtmlEntityData('uArr;', '⇑'),
  HtmlEntityData('uarr;', '↑'),
  HtmlEntityData('Uarrocir;', '⥉'),
  HtmlEntityData('Ubrcy;', 'Ў'),
  HtmlEntityData('ubrcy;', 'ў'),
  HtmlEntityData('Ubreve;', 'Ŭ'),
  HtmlEntityData('ubreve;', 'ŭ'),
  HtmlEntityData('Ucirc;', 'Û'),
  HtmlEntityData('ucirc;', 'û'),
  HtmlEntityData('Ucy;', 'У'),
  HtmlEntityData('ucy;', 'у'),
  HtmlEntityData('udarr;', '⇅'),
  HtmlEntityData('Udblac;', 'Ű'),
  HtmlEntityData('udblac;', 'ű'),
  HtmlEntityData('udhar;', '⥮'),
  HtmlEntityData('ufisht;', '⥾'),
  HtmlEntityData('Ufr;', '𝔘'),
  HtmlEntityData('ufr;', '𝔲'),
  HtmlEntityData('Ugrave;', 'Ù'),
  HtmlEntityData('ugrave;', 'ù'),
  HtmlEntityData('uHar;', '⥣'),
  HtmlEntityData('uharl;', '↿'),
  HtmlEntityData('uharr;', '↾'),
  HtmlEntityData('uhblk;', '▀'),
  HtmlEntityData('ulcorn;', '⌜'),
  HtmlEntityData('ulcorner;', '⌜'),
  HtmlEntityData('ulcrop;', '⌏'),
  HtmlEntityData('ultri;', '◸'),
  HtmlEntityData('Umacr;', 'Ū'),
  HtmlEntityData('umacr;', 'ū'),
  HtmlEntityData('uml;', '¨'),
  HtmlEntityData('UnderBar;', '_'),
  HtmlEntityData('UnderBrace;', '⏟'),
  HtmlEntityData('UnderBracket;', '⎵'),
  HtmlEntityData('UnderParenthesis;', '⏝'),
  HtmlEntityData('Union;', '⋃'),
  HtmlEntityData('UnionPlus;', '⊎'),
  HtmlEntityData('Uogon;', 'Ų'),
  HtmlEntityData('uogon;', 'ų'),
  HtmlEntityData('Uopf;', '𝕌'),
  HtmlEntityData('uopf;', '𝕦'),
  HtmlEntityData('UpArrow;', '↑'),
  HtmlEntityData('Uparrow;', '⇑'),
  HtmlEntityData('uparrow;', '↑'),
  HtmlEntityData('UpArrowBar;', '⤒'),
  HtmlEntityData('UpArrowDownArrow;', '⇅'),
  HtmlEntityData('UpDownArrow;', '↕'),
  HtmlEntityData('Updownarrow;', '⇕'),
  HtmlEntityData('updownarrow;', '↕'),
  HtmlEntityData('UpEquilibrium;', '⥮'),
  HtmlEntityData('upharpoonleft;', '↿'),
  HtmlEntityData('upharpoonright;', '↾'),
  HtmlEntityData('uplus;', '⊎'),
  HtmlEntityData('UpperLeftArrow;', '↖'),
  HtmlEntityData('UpperRightArrow;', '↗'),
  HtmlEntityData('Upsi;', 'ϒ'),
  HtmlEntityData('upsi;', 'υ'),
  HtmlEntityData('upsih;', 'ϒ'),
  HtmlEntityData('Upsilon;', 'Υ'),
  HtmlEntityData('upsilon;', 'υ'),
  HtmlEntityData('UpTee;', '⊥'),
  HtmlEntityData('UpTeeArrow;', '↥'),
  HtmlEntityData('upuparrows;', '⇈'),
  HtmlEntityData('urcorn;', '⌝'),
  HtmlEntityData('urcorner;', '⌝'),
  HtmlEntityData('urcrop;', '⌎'),
  HtmlEntityData('Uring;', 'Ů'),
  HtmlEntityData('uring;', 'ů'),
  HtmlEntityData('urtri;', '◹'),
  HtmlEntityData('Uscr;', '𝒰'),
  HtmlEntityData('uscr;', '𝓊'),
  HtmlEntityData('utdot;', '⋰'),
  HtmlEntityData('Utilde;', 'Ũ'),
  HtmlEntityData('utilde;', 'ũ'),
  HtmlEntityData('utri;', '▵'),
  HtmlEntityData('utrif;', '▴'),
  HtmlEntityData('uuarr;', '⇈'),
  HtmlEntityData('Uuml;', 'Ü'),
  HtmlEntityData('uuml;', 'ü'),
  HtmlEntityData('uwangle;', '⦧'),
  HtmlEntityData('vangrt;', '⦜'),
  HtmlEntityData('varepsilon;', 'ϵ'),
  HtmlEntityData('varkappa;', 'ϰ'),
  HtmlEntityData('varnothing;', '∅'),
  HtmlEntityData('varphi;', 'ϕ'),
  HtmlEntityData('varpi;', 'ϖ'),
  HtmlEntityData('varpropto;', '∝'),
  HtmlEntityData('vArr;', '⇕'),
  HtmlEntityData('varr;', '↕'),
  HtmlEntityData('varrho;', 'ϱ'),
  HtmlEntityData('varsigma;', 'ς'),
  HtmlEntityData('varsubsetneq;', '⊊︀'),
  HtmlEntityData('varsubsetneqq;', '⫋︀'),
  HtmlEntityData('varsupsetneq;', '⊋︀'),
  HtmlEntityData('varsupsetneqq;', '⫌︀'),
  HtmlEntityData('vartheta;', 'ϑ'),
  HtmlEntityData('vartriangleleft;', '⊲'),
  HtmlEntityData('vartriangleright;', '⊳'),
  HtmlEntityData('Vbar;', '⫫'),
  HtmlEntityData('vBar;', '⫨'),
  HtmlEntityData('vBarv;', '⫩'),
  HtmlEntityData('Vcy;', 'В'),
  HtmlEntityData('vcy;', 'в'),
  HtmlEntityData('VDash;', '⊫'),
  HtmlEntityData('Vdash;', '⊩'),
  HtmlEntityData('vDash;', '⊨'),
  HtmlEntityData('vdash;', '⊢'),
  HtmlEntityData('Vdashl;', '⫦'),
  HtmlEntityData('Vee;', '⋁'),
  HtmlEntityData('vee;', '∨'),
  HtmlEntityData('veebar;', '⊻'),
  HtmlEntityData('veeeq;', '≚'),
  HtmlEntityData('vellip;', '⋮'),
  HtmlEntityData('Verbar;', '‖'),
  HtmlEntityData('verbar;', '|'),
  HtmlEntityData('Vert;', '‖'),
  HtmlEntityData('vert;', '|'),
  HtmlEntityData('VerticalBar;', '∣'),
  HtmlEntityData('VerticalLine;', '|'),
  HtmlEntityData('VerticalSeparator;', '❘'),
  HtmlEntityData('VerticalTilde;', '≀'),
  HtmlEntityData('VeryThinSpace;', ' '),
  HtmlEntityData('Vfr;', '𝔙'),
  HtmlEntityData('vfr;', '𝔳'),
  HtmlEntityData('vltri;', '⊲'),
  HtmlEntityData('vnsub;', '⊂⃒'),
  HtmlEntityData('vnsup;', '⊃⃒'),
  HtmlEntityData('Vopf;', '𝕍'),
  HtmlEntityData('vopf;', '𝕧'),
  HtmlEntityData('vprop;', '∝'),
  HtmlEntityData('vrtri;', '⊳'),
  HtmlEntityData('Vscr;', '𝒱'),
  HtmlEntityData('vscr;', '𝓋'),
  HtmlEntityData('vsubnE;', '⫋︀'),
  HtmlEntityData('vsubne;', '⊊︀'),
  HtmlEntityData('vsupnE;', '⫌︀'),
  HtmlEntityData('vsupne;', '⊋︀'),
  HtmlEntityData('Vvdash;', '⊪'),
  HtmlEntityData('vzigzag;', '⦚'),
  HtmlEntityData('Wcirc;', 'Ŵ'),
  HtmlEntityData('wcirc;', 'ŵ'),
  HtmlEntityData('wedbar;', '⩟'),
  HtmlEntityData('Wedge;', '⋀'),
  HtmlEntityData('wedge;', '∧'),
  HtmlEntityData('wedgeq;', '≙'),
  HtmlEntityData('weierp;', '℘'),
  HtmlEntityData('Wfr;', '𝔚'),
  HtmlEntityData('wfr;', '𝔴'),
  HtmlEntityData('Wopf;', '𝕎'),
  HtmlEntityData('wopf;', '𝕨'),
  HtmlEntityData('wp;', '℘'),
  HtmlEntityData('wr;', '≀'),
  HtmlEntityData('wreath;', '≀'),
  HtmlEntityData('Wscr;', '𝒲'),
  HtmlEntityData('wscr;', '𝓌'),
  HtmlEntityData('xcap;', '⋂'),
  HtmlEntityData('xcirc;', '◯'),
  HtmlEntityData('xcup;', '⋃'),
  HtmlEntityData('xdtri;', '▽'),
  HtmlEntityData('Xfr;', '𝔛'),
  HtmlEntityData('xfr;', '𝔵'),
  HtmlEntityData('xhArr;', '⟺'),
  HtmlEntityData('xharr;', '⟷'),
  HtmlEntityData('Xi;', 'Ξ'),
  HtmlEntityData('xi;', 'ξ'),
  HtmlEntityData('xlArr;', '⟸'),
  HtmlEntityData('xlarr;', '⟵'),
  HtmlEntityData('xmap;', '⟼'),
  HtmlEntityData('xnis;', '⋻'),
  HtmlEntityData('xodot;', '⨀'),
  HtmlEntityData('Xopf;', '𝕏'),
  HtmlEntityData('xopf;', '𝕩'),
  HtmlEntityData('xoplus;', '⨁'),
  HtmlEntityData('xotime;', '⨂'),
  HtmlEntityData('xrArr;', '⟹'),
  HtmlEntityData('xrarr;', '⟶'),
  HtmlEntityData('Xscr;', '𝒳'),
  HtmlEntityData('xscr;', '𝓍'),
  HtmlEntityData('xsqcup;', '⨆'),
  HtmlEntityData('xuplus;', '⨄'),
  HtmlEntityData('xutri;', '△'),
  HtmlEntityData('xvee;', '⋁'),
  HtmlEntityData('xwedge;', '⋀'),
  HtmlEntityData('Yacute;', 'Ý'),
  HtmlEntityData('yacute;', 'ý'),
  HtmlEntityData('YAcy;', 'Я'),
  HtmlEntityData('yacy;', 'я'),
  HtmlEntityData('Ycirc;', 'Ŷ'),
  HtmlEntityData('ycirc;', 'ŷ'),
  HtmlEntityData('Ycy;', 'Ы'),
  HtmlEntityData('ycy;', 'ы'),
  HtmlEntityData('yen;', '¥'),
  HtmlEntityData('Yfr;', '𝔜'),
  HtmlEntityData('yfr;', '𝔶'),
  HtmlEntityData('YIcy;', 'Ї'),
  HtmlEntityData('yicy;', 'ї'),
  HtmlEntityData('Yopf;', '𝕐'),
  HtmlEntityData('yopf;', '𝕪'),
  HtmlEntityData('Yscr;', '𝒴'),
  HtmlEntityData('yscr;', '𝓎'),
  HtmlEntityData('YUcy;', 'Ю'),
  HtmlEntityData('yucy;', 'ю'),
  HtmlEntityData('Yuml;', 'Ÿ'),
  HtmlEntityData('yuml;', 'ÿ'),
  HtmlEntityData('Zacute;', 'Ź'),
  HtmlEntityData('zacute;', 'ź'),
  HtmlEntityData('Zcaron;', 'Ž'),
  HtmlEntityData('zcaron;', 'ž'),
  HtmlEntityData('Zcy;', 'З'),
  HtmlEntityData('zcy;', 'з'),
  HtmlEntityData('Zdot;', 'Ż'),
  HtmlEntityData('zdot;', 'ż'),
  HtmlEntityData('zeetrf;', 'ℨ'),
  HtmlEntityData('ZeroWidthSpace;', '​'),
  HtmlEntityData('Zeta;', 'Ζ'),
  HtmlEntityData('zeta;', 'ζ'),
  HtmlEntityData('Zfr;', 'ℨ'),
  HtmlEntityData('zfr;', '𝔷'),
  HtmlEntityData('ZHcy;', 'Ж'),
  HtmlEntityData('zhcy;', 'ж'),
  HtmlEntityData('zigrarr;', '⇝'),
  HtmlEntityData('Zopf;', 'ℤ'),
  HtmlEntityData('zopf;', '𝕫'),
  HtmlEntityData('Zscr;', '𝒵'),
  HtmlEntityData('zscr;', '𝓏'),
  HtmlEntityData('zwj;', '‍'),
  HtmlEntityData('zwnj;', '‌'),
];
