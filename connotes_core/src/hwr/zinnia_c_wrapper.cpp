#include <cstddef>
#include "zinnia.h"

extern "C" {

zinnia_recognizer_t* zinnia_recognizer_new() {
    return reinterpret_cast<zinnia_recognizer_t*>(zinnia::Recognizer::create());
}

void zinnia_recognizer_destroy(zinnia_recognizer_t* recognizer) {
    delete reinterpret_cast<zinnia::Recognizer*>(recognizer);
}

int zinnia_recognizer_open_from_ptr(zinnia_recognizer_t* recognizer, const char* ptr, size_t size) {
    if (!recognizer || !ptr || size == 0) return 0;
    return reinterpret_cast<zinnia::Recognizer*>(recognizer)->open(ptr, size) ? 1 : 0;
}

zinnia_result_t* zinnia_recognizer_classify(zinnia_recognizer_t* recognizer, const zinnia_character_t* character, size_t nbest) {
    if (!recognizer || !character) return nullptr;
    return reinterpret_cast<zinnia_result_t*>(
        reinterpret_cast<zinnia::Recognizer*>(recognizer)->classify(
            *reinterpret_cast<const zinnia::Character*>(character),
            nbest
        )
    );
}

zinnia_character_t* zinnia_character_new() {
    return reinterpret_cast<zinnia_character_t*>(zinnia::Character::create());
}

void zinnia_character_destroy(zinnia_character_t* character) {
    delete reinterpret_cast<zinnia::Character*>(character);
}

void zinnia_character_clear(zinnia_character_t* character) {
    if (character) reinterpret_cast<zinnia::Character*>(character)->clear();
}

void zinnia_character_set_width(zinnia_character_t* character, size_t width) {
    if (character) reinterpret_cast<zinnia::Character*>(character)->set_width(width);
}

void zinnia_character_set_height(zinnia_character_t* character, size_t height) {
    if (character) reinterpret_cast<zinnia::Character*>(character)->set_height(height);
}

int zinnia_character_add(zinnia_character_t* character, size_t id, int x, int y) {
    if (!character) return 0;
    return reinterpret_cast<zinnia::Character*>(character)->add(id, x, y) ? 1 : 0;
}

size_t zinnia_result_size(zinnia_result_t* result) {
    return result ? reinterpret_cast<zinnia::Result*>(result)->size() : 0;
}

const char* zinnia_result_value(zinnia_result_t* result, size_t i) {
    return result ? reinterpret_cast<zinnia::Result*>(result)->value(i) : nullptr;
}

float zinnia_result_score(zinnia_result_t* result, size_t i) {
    return result ? reinterpret_cast<zinnia::Result*>(result)->score(i) : 0.0f;
}

void zinnia_result_destroy(zinnia_result_t* result) {
    delete reinterpret_cast<zinnia::Result*>(result);
}

} // extern "C"
