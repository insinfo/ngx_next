// Barrel for the ported Angular markup (HTML/XML) parser.
//
// Ported from angular/packages/compiler/src/ml_parser/*.ts

export 'ast.dart'
    show
        Node,
        NodeContainer,
        NodeWithI18n,
        Text,
        Expansion,
        ExpansionCase,
        Attribute,
        StartTagComment,
        Element,
        Comment,
        Block,
        BlockParameter,
        LetDeclaration,
        Visitor,
        RecursiveVisitor,
        visitAll;
export 'entities.dart' show NAMED_ENTITIES, NGSP_UNICODE;
export 'html_parser.dart' show HtmlParser;
export 'html_tags.dart' show HtmlTagDefinition, getHtmlTagDefinition;
export 'html_whitespaces.dart'
    show
        PRESERVE_WS_ATTR_NAME,
        replaceNgsp,
        WhitespaceVisitor,
        SiblingVisitorContext,
        removeWhitespaces,
        visitAllWithSiblings;
export 'lexer.dart'
    show
        tokenize,
        TokenizeOptions,
        TokenizeResult,
        LexerRange,
        CursorError,
        CharacterReferenceType;
export 'parser.dart' show Parser, ParseTreeResult, TreeError;
export 'tags.dart'
    show
        TagContentType,
        TagDefinition,
        splitNsName,
        isNgContainer,
        isNgContent,
        isNgTemplate,
        getNsPrefix,
        mergeNsAndName;
export 'tokens.dart';
export 'xml_parser.dart' show XmlParser;
export 'xml_tags.dart' show XmlTagDefinition, getXmlTagDefinition;
