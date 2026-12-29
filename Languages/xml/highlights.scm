(STag (Name) @tag)
(ETag (Name) @tag)
(EmptyElemTag (Name) @tag)
(Attribute (Name) @attribute)
(PseudoAtt (Name) @attribute)
["version" "encoding" "standalone"] @attribute
[(AttValue) (PseudoAttValue) (VersionNum) (EncName) (SystemLiteral) (PubidLiteral) (EntityValue)] @string
(XMLDecl ["yes" "no" "\"" "'"] @string)
[(EntityRef) (CharRef) (PEReference)] @escape
(Comment) @comment

["xml" "xml-model" "xml-stylesheet" (PITarget)] @keyword

; Document type definitions

["DOCTYPE" "ELEMENT" "ATTLIST" "ENTITY" "NOTATION" "NDATA" "SYSTEM" "PUBLIC" "CDATA"] @keyword
["EMPTY" "ANY" "#PCDATA" "#REQUIRED" "#IMPLIED" "#FIXED" (StringType) (TokenizedType)] @keyword
(doctypedecl (Name) @type)
(elementdecl (Name) @tag)
(contentspec (children (Name) @tag))
(contentspec (Mixed (Name) @tag))
(AttlistDecl (Name) @tag)
(AttDef (Name) @attribute)
(Enumeration (Nmtoken) @constant)
(NotationType (Name) @constant)
(GEDecl (Name) @constant)
(PEDecl (Name) @constant)
(NotationDecl (Name) @constant)
(NDataDecl (Name) @constant)

["<" ">" "</" "/>" "<?" "?>" "<!" "<![" "]]>" "[" "]" "(" ")" ","] @punctuation
["=" "|" "*" "?" "+"] @operator
(PEDecl "%" @operator)
