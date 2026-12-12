// API endpoint for the hosted frontend. Override with `?api_base=` if needed.
window.API_BASE = "https://pledge-missouri-insights-iso.trycloudflare.com"; // no trailing slash
(function(){
	try{
		const params = new URLSearchParams(window.location.search);
		const urlParam = params.get('api_base');
		if(urlParam){
			window.API_BASE = urlParam;
		}
	}catch(e){
		// ignore
	}
})();
