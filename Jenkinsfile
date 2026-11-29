pipeline {
  agent { label 'travelmemory-srilekha' }

  options {
    timestamps()
    timeout(time: 40, unit: 'MINUTES')
    buildDiscarder(logRotator(numToKeepStr: '15'))
    disableConcurrentBuilds()
  }

  parameters {
    string(name: 'IMAGE_TAG', defaultValue: '', description: 'Tag pushed by CI (e.g. 13-89dab74)')
    booleanParam(name: 'SEED_DATA', defaultValue: false, description: 'Seed initial sample trip on first deploy')
  }

  environment {
    AWS_REGION    = 'ap-south-1'
    ACCOUNT_ID    = '550959117043'
    REGISTRY      = "${ACCOUNT_ID}.dkr.ecr.${AWS_REGION}.amazonaws.com"
    BACKEND_REPO  = 'travelmemory-backend'
    FRONTEND_REPO = 'travelmemory-frontend'
    APP_IP        = '65.1.101.173'
  }

  stages {
    stage('Checkout') {
      steps {
        checkout scm
      }
    }

    stage('SSH check') {
      steps {
        sshagent(credentials: ['app-pem-srilekha']) {
          sh 'ssh -o StrictHostKeyChecking=yes ubuntu@$APP_IP "hostname && docker ps"'
        }
      }
    }

    stage('Deploy to EC2') {
      steps {
        sh '''
          test -n "$IMAGE_TAG" || { echo "IMAGE_TAG parameter is required"; exit 1; }
          umask 077
          printf 'REGISTRY=%s\nIMAGE_TAG=%s\nCORS_ORIGIN=http://%s\n' "$REGISTRY" "$IMAGE_TAG" "$APP_IP" > .env
        '''
        sshagent(credentials: ['app-pem-srilekha']) {
          sh '''
            scp -o StrictHostKeyChecking=yes deploy/docker-compose.prod.yml deploy/gateway.conf .env ubuntu@$APP_IP:/opt/travelmemory/
            ssh -o StrictHostKeyChecking=yes ubuntu@$APP_IP "cd /opt/travelmemory && chmod 600 .env && \
              aws ecr get-login-password --region $AWS_REGION | docker login -u AWS --password-stdin $REGISTRY && \
              docker compose -f docker-compose.prod.yml pull && \
              docker compose -f docker-compose.prod.yml up -d --remove-orphans && \
              docker image prune -f"
          '''
        }
      }
    }

    stage('Smoke test') {
      steps {
        sh '''
          for i in $(seq 1 12); do
            curl -fsS http://$APP_IP/health && echo " API OK" && exit 0
            sleep 5
          done
          echo "Smoke test failed"; exit 1
        '''
      }
    }

    stage('Seed sample data') {
      when {
        expression { return params.SEED_DATA }
      }
      steps {
        sh '''
          curl -fsS -X POST http://$APP_IP/trip -H 'Content-Type: application/json' -d '{
            "tripName": "Incredible India", "startDateOfJourney": "2022-03-19", "endDateOfJourney": "2022-03-27",
            "placesVisited": "Delhi, Jaipur, Mumbai", "totalCost": 80000, "tripType": "leisure",
            "shortDescription": "A rich mix of culture and food.", "featured": true }'
        '''
      }
    }
  }
}
