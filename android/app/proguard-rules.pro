-dontwarn javax.lang.model.element.Modifier

# Scanning and text from photos (fork feature): google_mlkit_text_recognition
# refers to the optional non-Latin models, which aren't included.
-dontwarn com.google.mlkit.vision.text.chinese.**
-dontwarn com.google.mlkit.vision.text.devanagari.**
-dontwarn com.google.mlkit.vision.text.japanese.**
-dontwarn com.google.mlkit.vision.text.korean.**
