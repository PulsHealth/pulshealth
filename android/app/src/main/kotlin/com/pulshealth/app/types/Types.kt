package com.pulshealth.app.types

import androidx.annotation.StringRes
import com.pulshealth.app.R
import com.pulshealth.core.RecordType

/** How the app groups the types, in this order everywhere. */
enum class TypeCategory(@StringRes val label: Int) {
    ACTIVITY(R.string.category_activity),
    BODY(R.string.category_body),
}

@get:StringRes
val RecordType.label: Int
    get() = when (this) {
        RecordType.WEIGHT -> R.string.type_weight
        RecordType.WORKOUT -> R.string.type_workouts
    }

val RecordType.category: TypeCategory
    get() = when (this) {
        RecordType.WEIGHT -> TypeCategory.BODY
        RecordType.WORKOUT -> TypeCategory.ACTIVITY
    }
