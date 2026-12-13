# routes/api.s - Official Chirper benchmark API routes
.include "asmvel.inc"

route_group "/api"
    route_group "/v1"
        route "GET", "/chirps",         ChirpController_index, name="chirps.index"
        route "GET", "/chirps/{chirp}", ChirpController_show,  name="chirps.show"
    end_group
end_group
