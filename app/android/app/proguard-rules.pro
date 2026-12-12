# ML Kit (reconhecimento de texto da leitura guiada): o plugin referencia os
# reconhecedores de outros alfabetos, que não estão no app. Sem isto o R8
# do build de release falha com "Missing class".
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
