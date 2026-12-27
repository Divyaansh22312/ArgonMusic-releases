cmake_minimum_required(VERSION 3.22.1)
project(argon_discord_social LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

find_package(discord_partner_sdk REQUIRED CONFIG)
find_library(log-lib log)

add_library(argon_discord_social SHARED
    discord_social_bridge.cpp
)

target_link_libraries(argon_discord_social
    discord_partner_sdk::discord_partner_sdk
    ${log-lib}
)
