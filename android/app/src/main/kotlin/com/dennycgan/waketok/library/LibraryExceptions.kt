package com.dennycgan.waketok.library

class LibraryUnauthorizedException : RuntimeException()

class LibraryQueryException(message: String) : RuntimeException(message)
